---
layout: post
title: Cert Host Scraper
date: 2026-12-15 12:00 +0100
comments: true
tags:
- python
- security
- certificates
- cli
---
Every publicly trusted TLS certificate gets logged in certificate transparency (CT) logs, and anyone can search them. That's great for auditing, but it also means every subdomain that ever got a certificate is out there in public, including the staging box and the admin panel someone forgot about. I wanted a quick way to pull that list for a keyword and see which hosts are still alive, so I wrote [cert-host-scraper][0].

<!-- more -->

## What It Does

Give it a keyword and it searches a CT log provider, either [crt.sh][1] or [certkit.io][2], for matching hostnames. Each result gets probed and shown with its HTTP status code or a failure class. You can filter by status or error type, and output comes as a table or JSON.

```bash
cert-host-scraper search your-domain.com
```

If you only want the hostnames and don't want to touch them, use `list`:

```bash
cert-host-scraper list your-domain.com
```

## Under the Hood

- **Providers** query each CT log and turn the response into a list of URLs. Requests retry with exponential backoff.
- **Scraper** probes the URLs in batches, asynchronously, with a progress callback for the CLI.
- **Error classification** maps failed probes to a `ProbeStatus`, so a refused connection and a timeout don't look the same.

A lot of the work was in the unglamorous bits: deduplicating hostnames, handling the extra names that show up in crt.sh results, and rejecting a zero batch size or timeout instead of quietly hanging.

## Using It From an AI Client

There's also an MCP server with two tools, `search_certificates` and `list_certificates`. Adding it to a client is a small config block:

```json
{
  "mcpServers": {
    "cert-host-scraper": {
      "command": "cert-host-scraper",
      "args": ["mcp", "--stdio"]
    }
  }
}
```

Here are two examples of how that looks from a client.

**Example 1: searching and probing**

> Search certificates for example.com and tell me which hosts respond with a 200.

The assistant calls `search_certificates` with `domain: "example.com"`, probes each returned hostname, and filters for status 200.

**Example 2: listing hostnames only**

> List every hostname in the CT logs for example.com. Don't probe them.

The assistant calls `list_certificates` with `domain: "example.com"`, which returns the hostnames without making any requests to them.

## Setup

```bash
pipx install cert-host-scraper
```

The source is on [GitHub][0] under MIT.

_Note: only run this against domains you own or have permission to assess._

## Further Reading

- [Certificate Transparency][3]
- [crt.sh][1]

[0]: https://github.com/inverse/cert-host-scraper
[1]: https://crt.sh
[2]: https://www.certkit.io
[3]: https://certificate.transparency.dev/
