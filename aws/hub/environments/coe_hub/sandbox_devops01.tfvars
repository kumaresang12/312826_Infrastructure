#######################
## AWS Configuration ##
#######################

aws_region  = "us-east-1"
#aws_profile = "coe_test"

#########################
## Environment Context ##
#########################

environment  = "devops"
client_id    = "01"
client_name  = "devops"
project_name = "hub"


##########
## VPC ##
##########

vpc_cidr             = "172.17.0.0/21"
enable_dns_support   = true
enable_dns_hostnames = true

#############
## Subnets ##
#############

subnets = {
  # Public/Gateway Subnets (for NAT Gateway, Load Balancers, Bastion hosts)
  gateway_a = {
    cidr_block        = "172.17.0.0/24"
    availability_zone = "us-east-1a"
    type              = "Gateway"
    tags              = {}
  }
  gateway_b = {
    cidr_block        = "172.17.1.0/24"
    availability_zone = "us-east-1b"
    type              = "Gateway"
    tags              = {}
  }

  # Tools Subnets (private subnets for internal tools and services)
  tools_a = {
    cidr_block        = "172.17.2.0/24"
    availability_zone = "us-east-1a"
    type              = "Tools"
    tags              = {}
  }
  tools_b = {
    cidr_block        = "172.17.3.0/24"
    availability_zone = "us-east-1b"
    type              = "Tools"
    tags              = {}
  }
}

################
## Networking ##
################

# NAT Gateway for outbound internet access from private subnets
create_nat_gateway     = true
nat_gateway_subnet_key = "gateway_a"

# Subnets to route through NAT Gateway (private route table)
private_subnet_keys = [
  "tools_a",
  "tools_b"
]

# Subnets to route through Internet Gateway (public route table)
public_subnet_keys = [
  "gateway_a",
  "gateway_b"
]

#####################
## Naming Overrides ##
#####################

# Leave empty to use auto-generated names based on naming convention
vpc_name_override = ""
igw_name_override = ""
nat_name_override = ""

##########
## Tags ##
##########

additional_tags = {
  Owner       = "rai"
  Description = "Hub VPC for centralized network services"
}
