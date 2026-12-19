terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

locals {
  name = "${var.project_name}-${var.environment}"
  ami  = var.ami_id != "" ? var.ami_id : data.aws_ami.al2023.id

  # The app source lives at the repo root in app/ and is the same code CI
  # builds. The instance writes it to disk and builds the image on boot, so
  # there is only one copy of the app in the repo.
  user_data = templatefile("${path.module}/templates/user_data.sh.tftpl", {
    project_name            = var.project_name
    environment             = var.environment
    aws_region              = var.aws_region
    db_host                 = var.db_host
    db_port                 = var.db_port
    db_name                 = var.db_name
    db_user                 = var.db_user
    db_password             = var.db_password
    instance_id_placeholder = "pending"
    az_placeholder          = "pending"
    app_py                  = file("${path.root}/app/app.py")
    requirements_txt        = file("${path.root}/app/requirements.txt")
    dockerfile              = file("${path.root}/app/Dockerfile")
    index_html              = file("${path.root}/app/templates/index.html")
  })
}

# --------------------------------------------------------------- the ALB ---

resource "aws_lb" "this" {
  #checkov:skip=CKV2_AWS_20:HTTPS needs an ACM certificate and a domain; the project runs on the ALB DNS name for now (see the README).
  #checkov:skip=CKV2_AWS_28:WAF costs money per rule and per request; left out of the learning build and listed under "not done yet".
  #checkov:skip=CKV_AWS_91:Access logging needs an S3 bucket plus the region's ELB account id in its policy; left out of the learning build.
  name               = "${local.name}-alb"
  load_balancer_type = "application"
  internal           = false
  security_groups    = [var.alb_security_group_id]
  subnets            = var.public_subnet_ids
  idle_timeout       = 60

  # Off by default so the project can be destroyed in one command. Set
  # alb_deletion_protection = true for anything you care about.
  #checkov:skip=CKV_AWS_150:Off by default so a learning project can be destroyed in one command; the alb_deletion_protection variable turns it on.
  enable_deletion_protection = var.alb_deletion_protection

  # Drops malformed HTTP headers instead of forwarding them to the instances.
  drop_invalid_header_fields = true

  tags = {
    Name = "${local.name}-alb"
  }
}

resource "aws_lb_target_group" "app" {
  #checkov:skip=CKV_AWS_378:The target group talks to the instance over plain HTTP inside private subnets, behind the load balancer. TLS terminates at the ALB once there is a certificate.
  name     = "${local.name}-tg"
  port     = 80
  protocol = "HTTP"
  vpc_id   = var.vpc_id
  # instance (not ip): the targets are EC2 instances, registered by the ASG.
  target_type = "instance"

  deregistration_delay = 30

  health_check {
    enabled             = true
    path                = var.health_check_path
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  tags = {
    Name = "${local.name}-tg"
  }
}

resource "aws_lb_listener" "http" {
  #checkov:skip=CKV_AWS_2:HTTP only until there is a certificate and a domain.
  #checkov:skip=CKV_AWS_103:HTTP only until there is a certificate and a domain.
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}

# ------------------------------------------------------- instances and ASG --

resource "aws_launch_template" "app" {
  name_prefix   = "${local.name}-app-"
  image_id      = local.ami
  instance_type = var.instance_type
  user_data     = base64encode(local.user_data)

  vpc_security_group_ids = [var.app_security_group_id]

  dynamic "iam_instance_profile" {
    for_each = var.instance_profile_name == "" ? [] : [var.instance_profile_name]
    content {
      name = iam_instance_profile.value
    }
  }

  # IMDSv2 only. The status page script gets a token before it reads metadata.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      volume_size           = 8
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name = "${local.name}-app"
    }
  }

  tag_specifications {
    resource_type = "volume"
    tags = {
      Name = "${local.name}-app-volume"
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_autoscaling_group" "app" {
  name = "${local.name}-asg"

  vpc_zone_identifier = var.app_subnet_ids
  target_group_arns   = [aws_lb_target_group.app.arn]

  min_size         = var.asg_min_size
  desired_capacity = var.asg_desired_capacity
  max_size         = var.asg_max_size

  # ELB health, not just EC2 status: an instance that boots but fails the
  # target group health check gets replaced.
  health_check_type         = "ELB"
  health_check_grace_period = var.health_check_grace_period

  launch_template {
    id      = aws_launch_template.app.id
    version = "$Latest"
  }

  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 50
    }
  }

  dynamic "tag" {
    for_each = {
      Name = "${local.name}-app"
    }
    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }
}

resource "aws_autoscaling_policy" "cpu" {
  name                   = "${local.name}-cpu-target"
  autoscaling_group_name = aws_autoscaling_group.app.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = var.cpu_target_value
  }
}
