# Cloudflare's proxy doesn't cache web pages by default, only files like images and scripts.
# A cache rule makes chosen pages eligible, so repeat visits are answered at the edge instead
# of waking the site. Like redirects, a zone has one ruleset per phase, so every cache rule
# goes in this one resource. count makes it optional: no rules, no ruleset.
resource "cloudflare_ruleset" "cache" {
  count = length(var.cache_rules) > 0 ? 1 : 0

  zone_id     = var.zone_id
  name        = "default"
  description = ""
  kind        = "zone"
  phase       = "http_request_cache_settings"

  rules = [for r in var.cache_rules : {
    action      = "set_cache_settings"
    description = r.description
    expression  = r.expression
    enabled     = true

    action_parameters = {
      cache = true
      # Both branches build the same shape (mode and default) because a conditional must
      # return one type; default is null when the site's own header decides.
      edge_ttl = {
        mode    = r.edge_ttl == null ? "respect_origin" : "override_origin"
        default = r.edge_ttl
      }
      browser_ttl = {
        mode    = r.browser_ttl == null ? "respect_origin" : "override_origin"
        default = r.browser_ttl
      }
    }
  }]
}
