# One managed Linux instance: private subnet, no public IP, no SSH key, IMDSv2
# only, encrypted root volume. Administration happens through Session Manager and
# Patch Manager.

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "workload" {
  name               = "${var.name}-workload"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.workload.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "workload" {
  name = "${var.name}-workload"
  role = aws_iam_role.workload.name
}

resource "aws_instance" "workload" {
  ami                         = data.aws_ssm_parameter.al2023.value
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.private[0].id
  vpc_security_group_ids      = [aws_security_group.workload.id]
  iam_instance_profile        = aws_iam_instance_profile.workload.name
  associate_public_ip_address = false
  ebs_optimized               = true
  monitoring                  = true

  metadata_options {
    http_tokens   = "required"
    http_endpoint = "enabled"
  }

  root_block_device {
    encrypted   = true
    volume_type = "gp3"
    volume_size = 8
  }

  tags = {
    Name        = "${var.name}-workload"
    PatchGroup  = "linux-baseline"
    Environment = "lab"
  }

  depends_on = [aws_vpc_endpoint.interface, aws_vpc_endpoint.s3]

  lifecycle {
    ignore_changes = [ami]
  }
}

# Patch Manager: scan daily against the default Amazon Linux 2023 baseline. A
# separate association installs patches inside a maintenance window.
resource "aws_ssm_association" "patch_scan" {
  name                = "AWS-RunPatchBaseline"
  association_name    = "${var.name}-patch-scan"
  schedule_expression = "rate(1 day)"
  parameters = {
    Operation = "Scan"
  }
  targets {
    key    = "tag:PatchGroup"
    values = ["linux-baseline"]
  }
}

resource "aws_ssm_maintenance_window" "patch" {
  name     = "${var.name}-patch-window"
  schedule = "cron(0 10 ? * SUN *)"
  duration = 2
  cutoff   = 1
}

resource "aws_ssm_maintenance_window_target" "patch" {
  window_id     = aws_ssm_maintenance_window.patch.id
  resource_type = "INSTANCE"
  targets {
    key    = "tag:PatchGroup"
    values = ["linux-baseline"]
  }
}

resource "aws_ssm_maintenance_window_task" "patch_install" {
  window_id       = aws_ssm_maintenance_window.patch.id
  task_type       = "RUN_COMMAND"
  task_arn        = "AWS-RunPatchBaseline"
  max_concurrency = "1"
  max_errors      = "0"
  priority        = 1
  targets {
    key    = "WindowTargetIds"
    values = [aws_ssm_maintenance_window_target.patch.id]
  }
  task_invocation_parameters {
    run_command_parameters {
      parameter {
        name   = "Operation"
        values = ["Install"]
      }
      parameter {
        name   = "RebootOption"
        values = ["RebootIfNeeded"]
      }
    }
  }
}

output "instance_id" {
  value = aws_instance.workload.id
}
