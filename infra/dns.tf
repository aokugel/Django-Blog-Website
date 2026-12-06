# The site's A records, pointing at the cluster since the cutover on 2026-12-06.
# Rollback while the old box still exists: `terraform apply -var live=false`.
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
