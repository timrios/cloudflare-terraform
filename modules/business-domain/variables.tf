variable "zone_id" {
  description = "Cloudflare zone ID of the domain (dashboard: domain Overview, right-hand column)."
  type        = string

  # Zone IDs are 32 hex characters; catching a typo here beats a confusing API error later.
  validation {
    condition     = can(regex("^[0-9a-f]{32}$", var.zone_id))
    error_message = "zone_id must be 32 lowercase hex characters."
  }
}

variable "domain" {
  description = "The domain this module manages, e.g. example.com. Used to build every record name."
  type        = string

  # Lowercase labels separated by dots; stops a stray https:// or trailing dot reaching the API.
  validation {
    condition     = can(regex("^([a-z0-9]([a-z0-9-]*[a-z0-9])?\\.)+[a-z]{2,}$", var.domain))
    error_message = "domain must look like example.com: lowercase, no https://, no trailing dot."
  }
}

variable "email_provider" {
  description = "Who handles this domain's email: icloud, google, microsoft, or none. Sets the MX and SPF records."
  type        = string

  # No default on purpose: a forgotten value must be an error, not a silent switch to "none"
  # that would delete the MX records and stop the domain's email.
  validation {
    condition     = contains(["none", "icloud", "google", "microsoft"], var.email_provider)
    error_message = "email_provider must be one of: none, icloud, google, microsoft."
  }
}

variable "dkim_records" {
  description = "DKIM records from the mail provider, keyed by host part (e.g. \"sig1._domainkey\"). Each domain gets its own key."
  type = map(object({
    type    = string
    content = string
  }))
  default = {}

  validation {
    condition     = alltrue([for r in var.dkim_records : contains(["CNAME", "TXT"], r.type)])
    error_message = "Each DKIM record's type must be CNAME or TXT."
  }
}

variable "extra_records" {
  description = "Any other TXT, CNAME, MX or CAA records this domain needs (verification proofs, a mail-sending service, which certificate authorities may issue), keyed by a label you choose. name is the host part: \"send.mail\" or \"@\" for the bare domain. MX records also need a priority (lower is tried first). CAA records need a tag (issue, issuewild or iodef), with the authority or address as content."
  type = map(object({
    name     = string
    type     = string
    content  = string
    ttl      = optional(number, 3600)
    priority = optional(number)
    tag      = optional(string)
  }))
  default = {}

  # Keyed by label, not name, because several records can share a name (e.g. three TXT proofs at "@").
  validation {
    condition     = alltrue([for r in var.extra_records : contains(["CNAME", "TXT", "MX", "CAA"], r.type)])
    error_message = "Each extra record's type must be CNAME, TXT, MX or CAA."
  }

  # A CAA tag says what the record controls: issue (who may issue certificates), issuewild
  # (the same for wildcard certificates) or iodef (where to report violations). A typo would
  # only fail at apply time. The ternary keeps contains() from receiving null when tag is unset.
  validation {
    condition     = alltrue([for r in var.extra_records : r.type != "CAA" || contains(["issue", "issuewild", "iodef"], r.tag == null ? "" : r.tag)])
    error_message = "Each CAA extra record needs a tag of issue, issuewild or iodef."
  }

  # Cloudflare rejects an MX record without a priority, but only at apply time; catching it here is faster.
  validation {
    condition     = alltrue([for r in var.extra_records : r.type != "MX" || r.priority != null])
    error_message = "Each MX extra record needs a priority, e.g. priority = 10."
  }
}

variable "dmarc_policy" {
  description = "What receivers do with mail that fails SPF and DKIM: none (only report), quarantine (send to spam) or reject (bounce)."
  type        = string

  # Defaulting to none is safe: it never affects delivery. Tightening to quarantine or reject
  # should be a deliberate choice once the reports show legitimate mail passing.
  default = "none"

  validation {
    condition     = contains(["none", "quarantine", "reject"], var.dmarc_policy)
    error_message = "dmarc_policy must be one of: none, quarantine, reject."
  }
}

variable "dmarc_report_email" {
  description = "Address that receives DMARC reports, e.g. hello@example.com."
  type        = string

  # Deliberately loose: it only has to look like an address; the mail provider does the real check.
  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.dmarc_report_email))
    error_message = "dmarc_report_email must look like an email address, e.g. hello@example.com."
  }
}

variable "min_tls_version" {
  description = "Oldest TLS version visitors may use to connect. 1.2 is the safe default; 1.0 and 1.1 are obsolete."
  type        = string
  default     = "1.2"

  # The API takes these exact strings; anything else would fail at apply time.
  validation {
    condition     = contains(["1.0", "1.1", "1.2", "1.3"], var.min_tls_version)
    error_message = "min_tls_version must be one of: 1.0, 1.1, 1.2, 1.3."
  }
}

variable "hsts" {
  description = "HSTS (Strict-Transport-Security): tells browsers to use only https for this domain for max_age seconds. Set only the fields to change; the rest keep their defaults."

  # optional() lets a caller override one field without restating the others.
  type = object({
    enabled = optional(bool, true)
    # 6 months: long enough to protect returning visitors, short enough to recover if https ever breaks.
    max_age = optional(number, 15552000)
    # Off by default: browsers would refuse any subdomain that only works over http, and they remember it for max_age.
    include_subdomains = optional(bool, false)
    # Off by default: preload bakes the domain into browsers and takes months to undo.
    preload = optional(bool, false)
    # Also sends X-Content-Type-Options: nosniff, so browsers don't guess a file's type and run it as script.
    nosniff = optional(bool, true)
  })
  default = {}

  validation {
    condition     = var.hsts.max_age >= 0 && var.hsts.max_age <= 31536000 && floor(var.hsts.max_age) == var.hsts.max_age
    error_message = "hsts.max_age must be a whole number of seconds from 0 to 31536000 (one year)."
  }

  # These are the preload list's own entry rules (hstspreload.org); failing them here beats a rejected submission.
  validation {
    condition     = !var.hsts.preload || (var.hsts.include_subdomains && var.hsts.max_age >= 31536000)
    error_message = "hsts.preload needs include_subdomains = true and max_age = 31536000 (one year)."
  }
}

variable "cache_rules" {
  description = "Cache rules, in order: each makes matching requests eligible for Cloudflare's cache. edge_ttl is seconds at Cloudflare, ignoring the site's cache-control header; leave it out to follow the header instead. browser_ttl works the same way for visitors' browsers. Empty (the default) creates no cache ruleset."
  type = list(object({
    description = string
    expression  = string
    edge_ttl    = optional(number)
    browser_ttl = optional(number)
  }))
  default = []

  # A zero or fractional TTL would only fail at apply time. The plan's own minimum (2 hours on
  # Free, 1 hour on Pro, per Cloudflare's docs) isn't checked: the module can't know the plan.
  validation {
    condition = alltrue([
      for r in var.cache_rules : alltrue([
        for ttl in [r.edge_ttl, r.browser_ttl] : ttl == null ? true : (ttl >= 1 && floor(ttl) == ttl)
      ])
    ])
    error_message = "Each cache rule's edge_ttl and browser_ttl must be a whole number of seconds, 1 or more, or left out."
  }
}

variable "rate_limit_rules" {
  description = "Rate-limiting rules, counted per visitor IP. When one IP sends more than requests_per_period matching requests in period seconds, action applies for mitigation_timeout seconds. The defaults (10 and 10) are the only values the Free plan allows, and Free allows one rule. Empty (the default) creates no rate-limit ruleset."
  type = list(object({
    description         = string
    expression          = string
    requests_per_period = number
    period              = optional(number, 10)
    mitigation_timeout  = optional(number, 10)
    action              = optional(string, "block")
  }))
  default = []

  validation {
    condition     = alltrue([for r in var.rate_limit_rules : r.requests_per_period >= 1 && floor(r.requests_per_period) == r.requests_per_period])
    error_message = "Each rate-limit rule's requests_per_period must be a whole number, 1 or more."
  }

  # The API accepts only these periods; which ones a zone may use depends on its plan.
  validation {
    condition     = alltrue([for r in var.rate_limit_rules : contains([10, 60, 120, 300, 600, 3600], r.period)])
    error_message = "Each rate-limit rule's period must be one of 10, 60, 120, 300, 600 or 3600 seconds (Free allows only 10)."
  }

  validation {
    condition     = alltrue([for r in var.rate_limit_rules : contains(["block", "managed_challenge", "js_challenge", "challenge", "log"], r.action)])
    error_message = "Each rate-limit rule's action must be block, managed_challenge, js_challenge, challenge or log."
  }

  # 0 means "act only while over the limit" (throttling). Cloudflare requires it for the
  # challenge actions below Enterprise, so a challenge with a timeout would fail at apply.
  validation {
    condition = alltrue([
      for r in var.rate_limit_rules :
      contains([0, 10, 15, 20, 30, 40, 45, 60, 90, 120, 180, 240, 300, 480, 600, 900, 1200, 1800, 2400, 3600, 65535, 86400], r.mitigation_timeout)
      && (contains(["block", "log"], r.action) || r.mitigation_timeout == 0)
    ])
    error_message = "Each rate-limit rule's mitigation_timeout must be one of Cloudflare's values (10, 60, 600, 3600 and others; Free allows only 10), and 0 for a challenge action."
  }
}
