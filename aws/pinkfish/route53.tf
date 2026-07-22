resource "aws_route53_record" "pinkconnect" {
  count = var.enable_route53 ? 1 : 0

  zone_id = var.route53_zone_id
  name    = var.pinkconnect_hostname
  type    = "A"

  alias {
    name                   = var.enable_cloudfront ? aws_cloudfront_distribution.pinkconnect[0].domain_name : aws_lb.this["pinkconnect"].dns_name
    zone_id                = var.enable_cloudfront ? aws_cloudfront_distribution.pinkconnect[0].hosted_zone_id : aws_lb.this["pinkconnect"].zone_id
    evaluate_target_health = !var.enable_cloudfront
  }
}

resource "aws_route53_record" "pinkconnect_origin" {
  count = var.enable_route53 && var.enable_cloudfront ? 1 : 0

  zone_id = var.route53_zone_id
  name    = var.pinkconnect_origin_hostname
  type    = "A"

  alias {
    name                   = aws_lb.this["pinkconnect"].dns_name
    zone_id                = aws_lb.this["pinkconnect"].zone_id
    evaluate_target_health = true
  }
}

resource "aws_route53_record" "mcpfarm" {
  for_each = var.enable_route53 ? setunion(toset([var.mcpfarm_hostname]), var.mcpfarm_aliases) : toset([])

  zone_id = var.route53_zone_id
  name    = each.value
  type    = "A"

  alias {
    name                   = aws_lb.this["mcpfarm"].dns_name
    zone_id                = aws_lb.this["mcpfarm"].zone_id
    evaluate_target_health = true
  }
}
