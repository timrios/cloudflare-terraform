mock_provider "cloudflare" {}

variables {
  zone_id            = "00000000000000000000000000000000"
  domain             = "example.com"
  email_provider     = "none"
  dmarc_report_email = "hello@example.com"
}

# Both are optional: a domain that sets neither must get no ruleset, so existing domains plan no changes.
run "no_rules_by_default" {
  command = plan

  assert {
    condition     = length(cloudflare_ruleset.cache) == 0 && length(cloudflare_ruleset.rate_limit) == 0
    error_message = "Without cache_rules or rate_limit_rules, no ruleset should be created."
  }
}

run "cache_rule_overrides_or_respects_the_header" {
  command = plan

  variables {
    cache_rules = [
      { description = "pages", expression = "(http.request.method eq \"GET\")", edge_ttl = 7200 },
      { description = "follow the site", expression = "(true)" },
    ]
  }

  assert {
    condition     = cloudflare_ruleset.cache[0].phase == "http_request_cache_settings" && length(cloudflare_ruleset.cache[0].rules) == 2
    error_message = "Two cache rules should make one ruleset in the cache settings phase."
  }

  assert {
    condition     = cloudflare_ruleset.cache[0].rules[0].action_parameters.edge_ttl.mode == "override_origin" && cloudflare_ruleset.cache[0].rules[0].action_parameters.edge_ttl.default == 7200
    error_message = "edge_ttl = 7200 should override the origin's header for 7200 seconds."
  }

  assert {
    condition     = cloudflare_ruleset.cache[0].rules[1].action_parameters.edge_ttl.mode == "respect_origin" && cloudflare_ruleset.cache[0].rules[0].action_parameters.browser_ttl.mode == "respect_origin"
    error_message = "A TTL left out should follow the site's own cache-control header."
  }
}

run "rate_limit_counts_per_ip_with_free_plan_defaults" {
  command = plan

  variables {
    rate_limit_rules = [
      { description = "api", expression = "(starts_with(http.request.uri.path, \"/api/\"))", requests_per_period = 30 },
    ]
  }

  assert {
    condition     = cloudflare_ruleset.rate_limit[0].phase == "http_ratelimit" && cloudflare_ruleset.rate_limit[0].rules[0].action == "block"
    error_message = "A rate-limit rule should block, in the rate-limit phase, by default."
  }

  assert {
    condition     = cloudflare_ruleset.rate_limit[0].rules[0].ratelimit.period == 10 && cloudflare_ruleset.rate_limit[0].rules[0].ratelimit.mitigation_timeout == 10
    error_message = "period and mitigation_timeout should default to 10, the Free plan's only values."
  }

  assert {
    condition     = contains(cloudflare_ruleset.rate_limit[0].rules[0].ratelimit.characteristics, "cf.colo.id") && contains(cloudflare_ruleset.rate_limit[0].rules[0].ratelimit.characteristics, "ip.src")
    error_message = "The API needs both ip.src and cf.colo.id as characteristics."
  }
}

run "cache_ttl_must_be_whole_and_positive" {
  command = plan
  variables {
    cache_rules = [{ description = "x", expression = "(true)", edge_ttl = 0 }]
  }
  expect_failures = [var.cache_rules]
}

run "rate_limit_period_must_be_an_allowed_value" {
  command = plan
  variables {
    rate_limit_rules = [{ description = "x", expression = "(true)", requests_per_period = 30, period = 7 }]
  }
  expect_failures = [var.rate_limit_rules]
}

run "rate_limit_needs_at_least_one_request" {
  command = plan
  variables {
    rate_limit_rules = [{ description = "x", expression = "(true)", requests_per_period = 0 }]
  }
  expect_failures = [var.rate_limit_rules]
}

run "rate_limit_rejects_unknown_actions" {
  command = plan
  variables {
    rate_limit_rules = [{ description = "x", expression = "(true)", requests_per_period = 30, action = "deny" }]
  }
  expect_failures = [var.rate_limit_rules]
}

# Cloudflare requires mitigation_timeout = 0 for challenge actions below Enterprise.
run "rate_limit_challenge_needs_zero_timeout" {
  command = plan
  variables {
    rate_limit_rules = [{ description = "x", expression = "(true)", requests_per_period = 30, action = "managed_challenge" }]
  }
  expect_failures = [var.rate_limit_rules]
}
