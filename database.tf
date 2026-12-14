resource "aws_db_subnet_group" "photoshare" {
  name = "photoshare-db-subnets"

  subnet_ids = [
    aws_subnet.private_a.id,
    aws_subnet.private_b.id
  ]
}
resource "aws_db_instance" "photoshare" {
  identifier     = "photoshare-db"
  engine         = "postgres"
  instance_class = "db.t4g.micro"

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true

  db_name  = "photoshare"
  username = "dbadmin"

  manage_master_user_password = true

  db_subnet_group_name   = aws_db_subnet_group.photoshare.name
  vpc_security_group_ids = [aws_security_group.database.id]

  publicly_accessible = false
  multi_az            = false

  skip_final_snapshot = true
  deletion_protection = false

  tags = {
    Name = "photoshare-database"
  }
}
output "database_endpoint" {
  value = aws_db_instance.photoshare.endpoint
}