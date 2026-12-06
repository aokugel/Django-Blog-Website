# The site's A records. The first apply adopts the existing records unchanged apart from a short
# TTL. Cutover is `terraform apply -var live=true`; rollback is the same with live=false.
data "aws_route53_zone" "site" {
  name = var.domain
}

resource "aws_route53_record" "site" {
  for_each = toset([var.domain, "www.${var.domain}"])

  zone_id         = data.aws_route53_zone.site.zone_id
  name            = each.key
  type            = "A"
  ttl             = 60
  records         = [var.live ? aws_lightsail_static_ip.node.ip_address : var.old_ip]
  allow_overwrite = true
}
