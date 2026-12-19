# In a normal AWS account the instances get an IAM role instead of an SSH key.
# In an AWS Academy Learner Lab (create_instance_role = false) there is no role and
# no SSM; everything else works the same.
#
# Instances get an IAM role instead of an SSH key: no port 22 open anywhere,
# and access is logged in CloudTrail through SSM Session Manager.
#
# Connect with:  aws ssm start-session --target <instance-id>
# (needs the Session Manager plugin installed locally)

data "aws_iam_policy_document" "ec2_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "app" {
  count              = var.create_instance_role ? 1 : 0
  name               = "${local.name}-app-role"
  description        = "Role for the TechStore app instances"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume_role.json
}

# Managed policy: lets the preinstalled SSM agent register the instance.
resource "aws_iam_role_policy_attachment" "ssm" {
  count      = var.create_instance_role ? 1 : 0
  role       = aws_iam_role.app[0].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# CloudWatch agent permissions, ready for when I add the agent to user-data.
resource "aws_iam_role_policy_attachment" "cloudwatch_agent" {
  count      = var.create_instance_role ? 1 : 0
  role       = aws_iam_role.app[0].name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

resource "aws_iam_instance_profile" "app" {
  count = var.create_instance_role ? 1 : 0
  name  = "${local.name}-app-profile"
  role  = aws_iam_role.app[0].name
}
