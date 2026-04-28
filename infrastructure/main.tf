terraform {
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 4.16" }
  }
  required_version = ">= 1.2.0"

  backend "s3" {
    bucket         = "my-unique-tf-state-vault-12345" 
    key            = "crypto-api/terraform.tfstate"
    region         = "eu-central-1"
    dynamodb_table = "terraform-state-locks"
    encrypt        = true
  }
}

provider "aws" { 
  region = "eu-central-1" 
}

# 1. Network Data
data "aws_vpc" "default" { 
  default = true 
}

data "aws_subnets" "default" { 
  filter { 
    name   = "vpc-id"
    values = [data.aws_vpc.default.id] 
  } 
}

# 2. Security Groups
resource "aws_security_group" "alb_sg" {
  name        = "crypto-alb-sg"
  description = "Allow HTTP traffic to ALB"
  vpc_id      = data.aws_vpc.default.id

  ingress { 
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] 
  }
  
  egress { 
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"] 
  }
}

resource "aws_security_group" "server_sg" {
  name        = "crypto-server-sg"
  description = "Allow traffic only from ALB"
  vpc_id      = data.aws_vpc.default.id

  ingress { 
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb_sg.id] 
  }
  
  egress { 
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"] 
  }
}

# 3. Launch Template (Using your new Crypto API image)
resource "aws_launch_template" "api_template" {
  name_prefix            = "crypto-server-"
  image_id               = "ami-04e601abe3e1a910f"
  instance_type          = "t3.micro"
  vpc_security_group_ids = [aws_security_group.server_sg.id]

  user_data = base64encode(<<-EOF
              #!/bin/bash
              sudo apt-get update && sudo apt-get install -y docker.io
              sudo systemctl start docker && sudo systemctl enable docker
              # Pulling your new financial API
              docker run -d -p 80:8000 pattson22/crypto-ticker-api:latest
              EOF
  )
}

# 4. Application Load Balancer & Target Group
resource "aws_lb" "api_alb" {
  name               = "crypto-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb_sg.id]
  subnets            = data.aws_subnets.default.ids
}

resource "aws_lb_target_group" "api_tg" {
  name     = "crypto-tg"
  port     = 80
  protocol = "HTTP"
  vpc_id   = data.aws_vpc.default.id
  
  health_check {
    path                = "/"
    healthy_threshold   = 2
    unhealthy_threshold = 10
  }
}

resource "aws_lb_listener" "api_listener" {
  load_balancer_arn = aws_lb.api_alb.arn
  port              = "80"
  protocol          = "HTTP"
  
  default_action { 
    type             = "forward"
    target_group_arn = aws_lb_target_group.api_tg.arn 
  }
}

# 5. Auto-Scaling Group
resource "aws_autoscaling_group" "api_asg" {
  name                = "crypto-asg"
  vpc_zone_identifier = data.aws_subnets.default.ids
  target_group_arns   = [aws_lb_target_group.api_tg.arn]
  
  min_size         = 1
  max_size         = 3
  desired_capacity = 2

  launch_template {
    id      = aws_launch_template.api_template.id
    version = "$Latest"
  }
}

# 6. Observability (CloudWatch & SNS)
resource "aws_sns_topic" "api_alerts" {
  name = "crypto-cpu-alerts"
}

resource "aws_sns_topic_subscription" "email_target" {
  topic_arn = aws_sns_topic.api_alerts.arn
  protocol  = "email"
  endpoint  = "pattson22@gmail.com" 
}

resource "aws_cloudwatch_metric_alarm" "cpu_spike" {
  alarm_name          = "crypto-high-cpu"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = "2"
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = "60"
  statistic           = "Average"
  threshold           = "80"
  alarm_description   = "Monitors the Crypto API for CPU spikes."
  
  dimensions = { 
    AutoScalingGroupName = aws_autoscaling_group.api_asg.name 
  }
  
  alarm_actions = [aws_sns_topic.api_alerts.arn]
}

# 7. Output the Live URL
output "crypto_api_url" {
  value       = "http://${aws_lb.api_alb.dns_name}/api/v1/ticker"
  description = "Click this link in 3 minutes to see live crypto prices!"
}
