# The site's A records, pointing at the node's static IP.
data "aws_route53_zone" "site" {
  name = var.domain
}

resource "aws_route53_record" "site" {
  for_each = toset([var.domain, "www.${var.domain}"])

  zone_id         = data.aws_route53_zone.site.zone_id
  name            = each.key
  type            = "A"
  ttl             = 60
  records         = [aws_lightsail_static_ip.node.ip_address]
  allow_overwrite = true
}
