resource "aws_launch_template" "web" {
  name_prefix   = "photoshare-web-"
  image_id      = data.aws_ami.amazon_linux.id
  instance_type = var.instance_type
  monitoring {
    enabled = true
  }
  iam_instance_profile {
    name = "photoshare-project2-ec2"
  }

  network_interfaces {
    associate_public_ip_address = true
    delete_on_termination       = true
    security_groups             = [aws_security_group.web.id]
  }

  block_device_mappings {
    device_name = data.aws_ami.amazon_linux.root_device_name

    ebs {
      encrypted             = true
      delete_on_termination = true
      volume_type           = "gp3"
    }
  }

  metadata_options {
    http_tokens = "required"
  }

  user_data = base64encode(<<-EOF
    #!/bin/bash
    set -e
    dnf install -y httpd
    echo "<h1>PhotoShare - Deployed with Terraform</h1>" > /var/www/html/index.html
    systemctl enable --now httpd
  EOF
  )

  tags = {
    Name = "photoshare-web-template"
  }

  tag_specifications {
    resource_type = "instance"

    tags = {
      Name = "photoshare-asg-web"
    }
  }
}

resource "aws_autoscaling_group" "web" {
  name                      = "photoshare-asg"
  min_size                  = 2
  desired_capacity          = 2
  max_size                  = 3
  health_check_type         = "ELB"
  health_check_grace_period = 300

  vpc_zone_identifier = [
    aws_subnet.public_a.id,
    aws_subnet.public_b.id
  ]

  target_group_arns = [
    aws_lb_target_group.web.arn
  ]

  launch_template {
    id      = aws_launch_template.web.id
    version = aws_launch_template.web.latest_version
  }

  depends_on = [
    aws_route_table_association.public_a,
    aws_route_table_association.public_b,
    aws_lb_listener.http
  ]
}
resource "aws_autoscaling_policy" "cpu" {
  name                   = "photoshare-cpu-scaling"
  autoscaling_group_name = aws_autoscaling_group.web.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }

    target_value = 50.0
  }
}