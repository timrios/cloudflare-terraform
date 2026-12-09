# A rate limit stops one visitor (one IP) from hammering a costly part of a site: an order
# endpoint that calls a payment API, a form that sends email. One ruleset per phase again.
resource "cloudflare_ruleset" "rate_limit" {
  count = length(var.rate_limit_rules) > 0 ? 1 : 0

  zone_id     = var.zone_id
  name        = "default"
  description = ""
  kind        = "zone"
  phase       = "http_ratelimit"

  rules = [for r in var.rate_limit_rules : {
    action      = r.action
    description = r.description
    expression  = r.expression
    enabled     = true

    ratelimit = {
      # The API requires the data centre ID (cf.colo.id) beside the visitor's IP: Cloudflare
      # counts per data centre. The dashboard adds it silently, so it never shows there.
      characteristics     = ["ip.src", "cf.colo.id"]
      period              = r.period
      requests_per_period = r.requests_per_period
      mitigation_timeout  = r.mitigation_timeout
    }
  }]
}
