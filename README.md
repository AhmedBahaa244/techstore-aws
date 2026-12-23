# TechStore

A three-tier web application on AWS, built with Terraform.

I built this to have one project I understand end to end instead of five tutorial
projects. It is the infrastructure for a small e-commerce site: a load balancer in
front, app servers in private subnets running a container, and a MySQL database
that nothing on the internet can reach. The app counts visits in that database,
so the number on the page is proof the whole chain works.

Status: **it builds, it serves traffic, it uses the database, and it survived me
killing an instance.** It has been applied and destroyed in an AWS Academy
Learner Lab. The database is single-AZ in every run: `db_multi_az` is coded and
validated, but the lab does not allow Multi-AZ RDS, so a database failover has
never been tested. Everything that is missing is listed under
[Not done yet](#not-done-yet).

**Proof in one place.** CI is green
([run 50495820731](https://github.com/AhmedBahaa244/techstore-aws/actions/runs/50495820731):
terraform fmt, validate, tflint and checkov pass, and the app image builds and
answers `/health`). `docs/techstore-live.png`
is the page from a real run. The numbers from that run, including the instance
kill, are under [What it actually did when I ran it](#what-it-actually-did-when-i-ran-it).

## Architecture

![TechStore on AWS: an internet gateway and an Application Load Balancer in the
public subnets, an Auto Scaling group of two instances running the container in
the app subnets across two Availability Zones, and RDS MySQL in the db subnets
with no route to the internet](docs/architecture.svg)

The same picture as text, for when the image does not load:

```
                    Internet
                       |
              +--------+--------+
              |  Route 53 / DNS |      (not set up: I use the ALB DNS name)
              +--------+--------+
                       |
              +--------+--------+
              |  Internet Gateway|
              +--------+--------+
                       |
   VPC 10.0.0.0/16     |
   +---------------------------------------------------------------+
   |                                                               |
   |  public subnets (10.0.0.0/24, 10.0.1.0/24)                    |
   |  +-------------------------+     +--------------------------+ |
   |  | Application Load Balancer|    | NAT Gateway (single)     | |
   |  | :80, health check /health|    |                          | |
   |  +-----------+-------------+     +------------+-------------+ |
   |              |                                  |              |
   |  app subnets (10.0.10.0/24, 10.0.11.0/24)        |              |
   |  +--------------------------+   +----------------+-----------+ |
   |  | EC2 + Docker             |   | EC2 + Docker                | |
   |  | Flask app on port 80     |   | Flask app on port 80        | |
   |  | AZ a                     |   | AZ b                        | |
   |  +------------+-------------+   +-------------+--------------+ |
   |               |                               |                |
   |  db subnets (10.0.20.0/24, 10.0.21.0/24)  no route out          |
   |  +----------------------------------------------------------+  |
   |  | RDS MySQL 8.0 (single AZ in every run; flag not applied) |  |
   |  | visits table: one row, one counter                       |  |
   |  +----------------------------------------------------------+  |
   +---------------------------------------------------------------+
```

Two Availability Zones, three subnet tiers in each, and security groups that
chain one tier to the next.

## Layout

```
.
├── main.tf                     modules wired together, generated db password
├── variables.tf                everything you can change
├── outputs.tf                  the URL, the db endpoint, the dashboard link
├── iam.tf                      instance role for SSM (off in a Learner Lab)
├── versions.tf                 provider versions, default tags
├── .tflint.hcl                 tflint config (terraform + aws rulesets)
├── terraform.tfvars.example    copy to terraform.tfvars
├── backend.tf.example          S3 remote state, not used yet
├── modules/
│   ├── network/                VPC, subnets, IGW, NAT, route tables, flow logs
│   ├── security/               three security groups, chained
│   ├── compute/                launch template, ASG, ALB, target group
│   ├── database/               RDS MySQL, subnet group, parameter group
│   └── monitoring/             dashboard, four alarms, optional email
├── app/                        Flask app, Dockerfile, page template
├── docs/techstore-live.png     the page from a real run
└── .github/workflows/ci.yml    fmt, validate, tflint, checkov, image build
```

## What the app does

It is small on purpose, but it is a real application and not a static page.

- **A container on each instance.** The instance installs Docker, writes the app
  source to disk from the launch template, runs `docker build` once on boot, and
  starts the image under systemd with `Restart=always`. No registry is involved.
- **A counter in MySQL.** On startup the app creates a `visits` table if it is
  missing and inserts the single row it needs. Every page load runs
  `INSERT ... ON DUPLICATE KEY UPDATE hits = hits + 1`, which is atomic, then
  reads the row back. The number on the page comes from the database, not from
  the instance that answered.
- **`/` shows the count** plus the instance id, the Availability Zone, the
  container hostname and the database it is talking to.
- **`/health` is liveness only** and never touches the database. That is what the
  target group polls, so a slow database cannot take every instance out of
  service at once.
- **`/api/visits`** returns the same counter as JSON, which is what I used for
  the instance-kill test.
- **`/db-check`** runs an actual query and returns 503 with the error when the
  database is unreachable.

Reload the page a few times: the count goes up and the instance id and AZ
change, because the load balancer is sending each request to a different
instance in a different zone.

## Decisions and why

**Private subnets for the app tier.** The instances never take an inbound
connection from the internet. Only the load balancer is public. In a normal
account I would reach an instance through SSM Session Manager, which goes through
the instance role and not through an open port.

**A separate database tier with no route to the internet.** The db subnets have a
route table with only the local route. RDS does not need outbound access, and
removing it means there is nothing to misconfigure later. The database is also
`publicly_accessible = false`, which is the setting people forget when they put
RDS in a public subnet and rely on the security group alone.

**Security groups reference each other, not CIDR blocks.** The app group accepts
port 80 only from the ALB group, and the db group accepts 3306 only from the app
group. I could have written `10.0.0.0/16` everywhere and it would work, but then
any host in the VPC could talk to the database. Referencing the group means the
rule follows the ALB, even if its IPs change.

**ALB, not NLB.** The traffic is HTTP from browsers. An ALB understands HTTP: it
does path routing, it terminates TLS later, it sends proper health checks to
`/health`, and it gives per-target metrics in CloudWatch. An NLB works at layer 4
and is the right choice for TCP, UDP, static IPs or extreme throughput. None of
that applies here.

**One NAT gateway by default.** A NAT gateway costs about $0.045/hour in
eu-central-1, so two of them double a bill I am paying myself. With
`single_nat_gateway = true` both AZs share the NAT in the first public subnet. It
is a real tradeoff and I am not hiding it: if that AZ fails, the instances in the
other AZ stay up but lose outbound access (package updates, SSM). Set
`single_nat_gateway = false` for one NAT per AZ, which is what production would
use.

**Multi-AZ on a flag, default off, and never applied.** `db_multi_az = true`
adds a standby in the second AZ and automatic failover. It roughly doubles the
database cost, so the default is single-AZ. It is also the one thing here I could
not prove: the AWS Academy Learner Lab does not support Multi-AZ RDS deployments,
and it denies `rds:ModifyDBInstance`, so the flag cannot be turned on there even
against a running database. The variable is coded and validated (`terraform
validate`, `tflint`, `checkov`); no run has ever created a standby, and no
database failover has been tested. On a real account it is one line in
`terraform.tfvars`. The app tier is always across two AZs, because that part is
free.

**Target tracking on CPU, not a step policy.** One policy, target 60% average
CPU, min 2 and max 3 instances in the lab (4 in the default config). Step scaling
needs me to guess thresholds and cooldowns; target tracking does the adjusting.

**ELB health checks, not EC2 status checks.** `health_check_type = "ELB"` means
an instance that boots but stops serving gets replaced by the ASG, not just
marked as running. The grace period is 420 seconds because the instance installs
Docker, builds an image and starts a container before it can answer, which takes
much longer than the nginx setup this project started with.

**The app is built on the instance, not pulled from a registry.** This is a
Learner Lab constraint and a real limitation, not a design I would defend. The
lab cannot create an instance profile, so the instance has no AWS credentials and
cannot authenticate to ECR. Writing the source into the launch template and
building it on boot is the version that works without IAM. On a real account I
would push the image from CI to ECR and have the instance pull it.

**Generated database password.** `random_password` creates it, RDS gets it, and
`terraform output -raw db_password` prints it. It also lives in the state file,
which is why `terraform.tfstate` is gitignored and why the S3 backend example
turns on encryption and versioning.

**IMDSv2 required.** The launch template sets `http_tokens = "required"` and the
bootstrap fetches a token before reading metadata.

## How to run it

You need an AWS account, the AWS CLI configured, and Terraform 1.5 or newer.

```bash
cp terraform.tfvars.example terraform.tfvars
# edit region and sizes if you want

terraform init
terraform plan
terraform apply
```

First apply takes about 12 to 16 minutes, most of it RDS. The instances start
after the database exists, because the app needs the endpoint at boot, and then
take another 3 to 4 minutes to build the image and pass the health check. Then:

```bash
terraform output website_url     # http://<alb-dns-name>
terraform output -raw db_password
```

Open the URL. The page shows the visit counter, the instance id and the AZ.
Refresh a few times and both change.

```bash
curl -i http://$(terraform output -raw alb_dns_name)/health
curl -s http://$(terraform output -raw alb_dns_name)/api/visits
```

### Running it in an AWS Academy Learner Lab

The Learner Lab account cannot create IAM roles or instance profiles, and it
denies `rds:ModifyDBInstance` and `autoscaling:StartInstanceRefresh`. Set these
in `terraform.tfvars`:

```hcl
aws_region                 = "us-west-2"   # the lab's region, from AWS Details
create_instance_role       = false
enable_flow_logs           = false
enable_enhanced_monitoring = false
```

With those off the instances run without a role, so no SSM and no flow logs and
no RDS enhanced monitoring. Everything else is the same. The lab gives a $20
budget and a three-hour session, which is enough for one apply, the instance-kill
test and a destroy. Both of my runs used $0 of it.

Keep `db_multi_az = false` there. The lab's service restrictions say Multi-AZ RDS
deployments are not supported, and every run recorded below is single-AZ because
of it.

### Proving the app tier survives an instance dying

This tests the app tier only. The database is single-AZ in the lab, so an AZ
failure would still take it down; a database failover needs a Multi-AZ instance
and has not been run (see the Multi-AZ note above).

Kill an instance the right way, through the Auto Scaling group, so the load
balancer drains it first:

```bash
aws autoscaling terminate-instance-in-auto-scaling-group \
  --instance-id <id> --no-should-decrement-desired-capacity

# in another terminal, watch the counter keep climbing
while true; do curl -s http://<alb-dns>/api/visits; echo; sleep 3; done
```

## What it actually did when I ran it

Runs in an AWS Academy Learner Lab account, region us-west-2, on 19 December
2026. They were torn down afterwards and the session ended with the lab reporting
$0 of its $20 budget used.

**Run one, the infrastructure with a static page:**

- `GET /health` returned `200 OK` with `Server: nginx/1.30.8`.
- Six requests in a row were served by two instances in two AZs, so the load
  balancer was spreading traffic.
- The page reported the RDS port reachable, which was a TCP check at that point.

**Run two, the app and the database:**

- `Apply complete! Resources: 43 added`.
- The page and `/api/visits` returned a counter stored in MySQL, not a value
  generated in the container.
- 8 requests in a row: hits went 2, 3, 4, 5, 6, 7, 8, 9 while the answering
  instance flipped between `i-091e6e4b0508dbd91` in us-west-2b and
  `i-05f0760c23db0c7ba` in us-west-2a. One counter, two instances, two zones,
  one database.
- Then I terminated the us-west-2b instance through the Auto Scaling group. The
  counter stood at 11. During the kill, 10 requests in 60 seconds returned hits
  12 to 21, every one answered by the surviving instance, and **none of them
  failed**.
- The replacement was registered healthy and served its first request 2 minutes
  39 seconds after the kill. The counter carried on from where it was.
- After the replacement, hits ran 22 to 27 alternating between the two zones
  again, this time with the new instance `i-087b1283fdacc5f57`.
- `docs/techstore-live.png` is the page from that run, after the kill: counter
  28, served by `i-05f0760c23db0c7ba` in us-west-2a.

**Run three, checking the hardening:**

- `Apply complete! Resources: 43 added` (the extra one is the locked-down default
  security group).
- The VPC's default security group came up with 0 inbound and 0 outbound rules.
- The load balancer attribute `routing.http.drop_invalid_header_fields.enabled`
  came back `true`.
- The database came back with `EnabledCloudwatchLogsExports = ["error",
  "slowquery"]`.
- The app answered with a real counter: `{"hits":1, ...}`.
- Flow logs and RDS enhanced monitoring did **not** come up, because both need an
  IAM role and the lab forbids IAM. They are coded and validated but not yet
  proven. See the limitations below.

One caveat about the screenshot, since it matters if someone asks: the machine I
run from blocks plain HTTP in its browser, so I saved the exact HTML the load
balancer served and rendered that. The curl output is the harder evidence.

## What the numbers mean

The numbers in the run log above are the ones people ask about, so this is
exactly what each one counts and how it was measured.

**`Apply complete! Resources: 43 added`** is Terraform's own count of the
resources one apply created, summed over the five modules. It belongs to that
configuration, not to the repository: turning flow logs and enhanced monitoring
on adds an IAM role, a policy and a log group, and `single_nat_gateway = false`
adds a NAT gateway and an Elastic IP for the second Availability Zone.

**`2 minutes 39 seconds`** is the time from the
`terminate-instance-in-auto-scaling-group` call to the first request answered by
the replacement instance. It includes the load balancer draining the old
instance, the Auto Scaling group launching a new one, Docker being installed,
the image being built on the instance, and the health check passing. It is one
observation on `t3.micro` in `us-west-2` in a Learner Lab, not a service level.
Most of it is the image build, so the number moves with the instance type.

**`10 of 10 requests`** is one request every six seconds for sixty seconds from
a single client against `/api/visits` while the Auto Scaling group replaced the
instance: ten 200s, no failures. The earlier test that lost one request out of
twelve is in [Things that went wrong](#things-that-went-wrong-while-i-built-this);
the difference between the two runs is where the instance was terminated, not
luck.

**`137 passed, 0 failed, 17 skipped`** is checkov's own tally over this
repository at that commit, run on my machine. CI runs checkov too, but the
Actions summary does not print the pass/fail split, so the number comes from the
local run. Every skip has its reason inline in the Terraform.

To measure the failover numbers yourself rather than take them on trust:

```bash
aws autoscaling terminate-instance-in-auto-scaling-group \
  --instance-id <id> --no-should-decrement-desired-capacity

# in another terminal, one request every six seconds for a minute
for _ in $(seq 1 10); do
  curl -s -o /dev/null -w '%{http_code}\n' \
    "http://$(terraform output -raw alb_dns_name)/api/visits"
  sleep 6
done
```

## CI

`.github/workflows/ci.yml` has two jobs.

The `terraform` job runs, in order: `fmt -check -recursive`, `init
-backend=false`, `validate`, `tflint --init` then `tflint --recursive`, and
checkov with the terraform framework. None of that needs AWS credentials. The
`plan` step runs only if an `AWS_ROLE_ARN` repository secret exists, because
planning needs a real account, and it assumes the role through GitHub OIDC rather
than storing access keys.

Current result on my machine: fmt clean, tflint clean, checkov 137 passed, 0
failed, 17 skipped. Every skip has its reason written inline in the code, and
they are the HTTPS/WAF items, the module-boundary false positives, and the
variables that default to the cheap or destroyable option.

The `app` job builds `app/Dockerfile` with buildx, runs the container, and curls
`/health` until it answers. It does not push the image anywhere.

What CI does not do: deploy. Nothing in this repo changes AWS when you push. I
apply from my machine on purpose, so I can read the plan before it runs.

## Cost

This is the part to be careful with. In `eu-central-1`, roughly:

| Resource | Approximate cost |
| --- | --- |
| NAT gateway (1) | $0.045/hour, about $32/month |
| Application Load Balancer | $0.0225/hour, about $16/month, plus LCU |
| 2 x t3.micro instances | about $15/month together |
| RDS db.t3.micro, single AZ, 20 GB gp3 | about $15/month |
| EIP on the NAT gateway | free while attached to it |

So roughly $0.10 to $0.12 an hour, or about **$2.50 to $3 a day** if you leave it
running. Multi-AZ doubles the RDS part, one NAT per AZ adds another $32 a month,
and flow logs plus enhanced monitoring add a few dollars a month. Prices change
and differ per region, so check the AWS pricing page before you leave anything on
overnight.

What I do: apply, test, destroy the same day. If you are going to leave it up,
set a budget alarm first.

## Destroy

```bash
terraform destroy
```

That removes everything Terraform created. Things that can block it:

1. `db_deletion_protection = true` on the database, or `alb_deletion_protection =
   true` on the load balancer. Set them to false and apply first.
2. **RDS leaves a log group behind.** When log exports are on, the instance
   creates `/aws/rds/instance/<identifier>/error`, and deleting the instance does
   not delete it. It costs almost nothing but it is not clean. Remove it with:
   `aws logs delete-log-group --log-group-name /aws/rds/instance/techstore-dev-mysql/error`
3. If `terraform destroy` fails halfway, delete in this order by hand: the Auto
   Scaling Group first (set minimum to 0 so it stops replacing instances), then
   the load balancer, then the RDS instance, then the NAT gateway and its Elastic
   IP, then the VPC. That order avoids dependency errors and avoids paying for a
   NAT gateway you thought was gone.

## Not done yet

Being explicit, because a repo that claims more than it does is worse than a
smaller repo.

- **The database password reaches the container through a file on the instance.**
  The bootstrap writes `/etc/techstore.env` with mode 0600 and the container reads
  it with `--env-file`. That is better than a password in the image, and it is
  not good enough: the password also sits in the launch template user data, which
  anyone with console read access can see. Production would use Secrets Manager
  or SSM Parameter Store and grant the instance role read access to that one
  secret. I did not, because the lab cannot create the role.
- **The image is built on the instance, not pulled from a registry.** Slower
  boots, no image scanning, no single artifact you can point at. The fix is ECR
  plus an instance profile.
- **VPC flow logs and RDS enhanced monitoring are coded but never ran.** Both
  need IAM roles the lab refuses to create. They pass validate, tflint and
  checkov; they have not been applied.
- **No HTTPS.** Port 80 only. HTTPS needs an ACM certificate, which needs a
  domain, which costs money every year. When I add it: certificate, listener on
  443, HTTP listener redirecting to 443, Route 53 alias record.
- **No custom domain, no CloudFront, no WAF.** All three make sense in front of a
  public site and none is here.
- **No remote state.** Local state for now, `backend.tf.example` has the S3
  version.
- **No CloudWatch agent**, so no application logs or memory metrics, only the
  default EC2, ALB and RDS metrics. The role permissions are attached and waiting.
- **Alarms have no notification unless you set `alarm_email`**, and AWS sends a
  confirmation email you have to click before anything is delivered.
- **No automated tests for the infrastructure.** No Terratest, no integration
  test that applies and curls. The instance-kill test above was done by hand.
- **A database failover is untested.** `db_multi_az` is coded and validated but
  has never been applied: the Learner Lab does not support Multi-AZ RDS and
  denies `rds:ModifyDBInstance`. Until a run creates a standby and fails over to
  it, "the database survives losing an AZ" is a design, not a result.
- **Single region.** If the region goes down, so does everything.
- **The app tier is stateless, but the counter is a single row.** It is atomic and
  it survives an instance dying, which is what the instance-kill test shows. It is not
  a design for real traffic: at that point the counter becomes a write bottleneck
  and belongs in a queue or a cache.
- **No sessions, no users, no product catalogue.** The name promises a store; the
  app is a counter with a database behind it. I would rather say that than pad
  the repo with code I cannot explain.

## Gotchas this setup has to handle

These are the failure modes the code is built around, so you do not meet them for
the first time at 2am:

- **An instance can boot and still be useless.** Docker install, image build and
  container start take 3 to 4 minutes. Until the container answers, the instance
  is running but not serving. That is why the health check is `/health`, why the
  target group needs two healthy checks, and why the ASG grace period is 420
  seconds.
- **A 502 from the ALB usually means the target is not listening yet.** During a
  scale-out event you will see a few.
- **`terraform destroy` will refuse to delete a protected database or load
  balancer.** Flip the flag, apply, destroy again.
- **A database security group that allows the whole VPC CIDR works, and that is
  the problem.** Referencing the app security group instead is the fix.
- **The NAT gateway is a single point of failure for outbound traffic** when
  `single_nat_gateway = true`. The site stays up if that AZ fails, but the
  instances in the other AZ lose package updates and SSM until it comes back.
- **RDS leaves its log group behind on destroy.** See the destroy section.

## Things that went wrong while I built this

**The lab would not let me create IAM.** The first apply failed with
`AccessDenied` on the IAM role, and there was no `LabInstanceProfile` in the
account to borrow. I added the `create_instance_role` variable: with it false,
the launch template is created without an instance profile and everything else
works. The cost is that SSM access is gone in the lab, so I manage instances from
the console there.

**The lab also denies `rds:ModifyDBInstance`.** This only appeared because an
earlier interrupted apply left the database outside Terraform state, so I
imported it, and the import made Terraform plan a password update. The fix was to
stop importing: I deleted that database by hand and let Terraform create a fresh
one. Create is allowed, modify is not.

**I killed my own apply and left orphans behind.** I started `terraform apply` in
a way that died with my shell. Two NAT gateways and a database ended up existing
in AWS but not in state. The next apply failed with `Elastic IP address already
associated`, because the EIP was in state but the orphan NAT was holding it. I
deleted both NAT gateways by hand, imported the load balancer, deleted the orphan
database, and applied again. Lesson: let an apply finish. Killing it is how state
and reality drift apart, and cleaning up took longer than waiting would have.

**The app connected to the database and then could not use it.** Every query
returned `Table 'techstore.visits' doesn't exist`. I had written the function that
creates the table and never called it. The connection itself was fine, which is
exactly why this was confusing: the security groups and the routing were correct
and the app was still broken. Fixed by calling it at process start, which is safe
with two gunicorn workers because the create and the insert are both idempotent.

**One request failed during the first failover test.** I terminated an instance
directly with the API instead of letting the Auto Scaling group take it out
first. Out of 12 requests, 11 returned 200 and one failed at the connection level
right at the moment of termination. The 30 second deregistration delay only helps
if the instance is removed from the target group while it is still alive. On the
second attempt I terminated through the ASG and 10 out of 10 requests succeeded
during the kill.

**Destroy was clean except for one thing.** RDS left its CloudWatch log group
behind, because enabling log exports creates the group and deleting the instance
does not remove it. I deleted it by hand. The destroy section now says so.

## Troubleshooting

The run log below is the narrative. This is the same knowledge arranged for the
moment something breaks while you are running it.

| What you see | What it means | What to do |
| --- | --- | --- |
| `AccessDenied` on `iam:CreateRole` during the first apply | the Learner Lab forbids IAM | set `create_instance_role = false`, `enable_flow_logs = false` and `enable_enhanced_monitoring = false`, then apply again |
| `AccessDenied` on `rds:ModifyDBInstance`, usually right after an import | the lab lets you create a database but not change one | do not import the database: delete it by hand and let Terraform create a fresh one |
| `Elastic IP address already associated` when creating the NAT gateway | an interrupted apply left a NAT gateway outside the state file, holding the EIP | delete the orphan NAT gateways in the console, import what is real, apply again |
| The page shows `Table 'techstore.visits' doesn't exist` | the container reached MySQL, but the table was never created | the app creates it at process start; read `docker logs` on the instance and restart the container |
| `502 Bad Gateway` from the ALB during or just after a scale-out | the instance is running but the container is not listening yet: 3 to 4 minutes of install and build | wait for two healthy checks; the ASG grace period is 420 seconds for this reason |
| An instance never becomes healthy and the ASG keeps replacing it | the user-data script failed before the container started | read `/var/log/cloud-init-output.log` on the instance |
| `terraform destroy` stops on the database or the load balancer | deletion protection is on | set `db_deletion_protection = false` and `alb_deletion_protection = false`, apply, then destroy |
| `/aws/rds/instance/techstore-dev-mysql/error` is still there after destroy | RDS creates the log group for log exports and does not delete it | `aws logs delete-log-group --log-group-name /aws/rds/instance/techstore-dev-mysql/error` |
| The ALB DNS name does not answer from your machine | the target group has no healthy targets, or your address is not allowed to the load balancer | check target health first, then the load balancer security group |
| `terraform plan` wants to replace things you did not change | state and AWS drifted, usually after an apply was killed | do not kill an apply; reconcile by hand before the next one |

## Things I would do differently

- Remote state from the beginning. Moving state later is annoying and the local
  file holds a database password.
- Push the image to ECR from CI and pull it on the instance, instead of building
  on boot.
- Put the database password in Secrets Manager and give the instance role read
  access to that one secret.
- One NAT per AZ if this were real, and I would write the cost tradeoff down
  before building, not after.
- Add a real integration test that applies the stack, curls the app and destroys
  it, instead of doing that by hand three times.
