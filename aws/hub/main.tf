############################
## VPC Module ##
############################

module "vpc" {
  source = "./modules/vpc"

  vpc_cidr             = var.vpc_cidr
  vpc_name             = local.vpc_name
  enable_dns_support   = var.enable_dns_support
  enable_dns_hostnames = var.enable_dns_hostnames
  tags                 = local.common_tags
}

############################
## Subnets Module ##
############################

module "subnets" {
  source = "./modules/subnets"

  vpc_id  = module.vpc.vpc_id
  subnets = var.subnets
  tags    = local.common_tags
}

############################
## Networking Module ##
############################

module "networking" {
  source = "./modules/networking"

  vpc_id   = module.vpc.vpc_id
  igw_name = local.internet_gateway_name
  
  # NAT Gateway configuration
  enable_nat_gateway    = var.create_nat_gateway
  nat_gateway_subnet_id = var.create_nat_gateway && var.nat_gateway_subnet_key != "" ? module.subnets.subnet_ids[var.nat_gateway_subnet_key] : null
  nat_gateway_name      = local.nat_gateway_name

  # Route table configuration
  create_public_route_table = length(var.public_subnet_keys) > 0
  private_route_table_name  = local.private_route_table_name
  public_route_table_name   = local.public_route_table_name
  
  private_subnet_ids = [for key in var.private_subnet_keys : module.subnets.subnet_ids[key]]
  public_subnet_ids  = [for key in var.public_subnet_keys : module.subnets.subnet_ids[key]]

  tags = local.common_tags

  depends_on = [module.vpc, module.subnets]
}
