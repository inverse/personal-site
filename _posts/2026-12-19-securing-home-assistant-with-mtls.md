---
layout: post
title: Securing Home Assistant with mutual TLS (mTLS)
date: 2026-12-19 10:30 +0100
comments: true
tags:
- home-assistant
- home-automation
- security
- self-hosted
- certificates
- cloudflare
---

If you expose Home Assistant to the internet, mutual TLS (mTLS) lets you require every client to present a certificate before a request gets through. Unlike standard TLS, where only the server proves its identity, the client has to prove its identity too. This post covers why you'd want it and how to set it up with Cloudflare.

<!-- more -->

## Why mTLS?

Suppose you're running [haaska-js](https://github.com/inverse/haaska-js), an Alexa-to-Home Assistant bridge, on AWS Lambda. Your Home Assistant URL is public, and the only thing protecting it is a long-lived bearer token, which can leak.

With mTLS, a leaked token on its own isn't enough: an attacker also needs the client certificate. It's like requiring both a key (token) and a keycard (certificate) to enter a building.

It also protects you from **upstream vulnerabilities**. If a security flaw is found in Home Assistant itself, attackers can't reach it to exploit it without a valid client certificate.

## How mTLS Works

```mermaid
sequenceDiagram
    participant C as Client (Lambda)
    participant CF as Cloudflare edge
    participant HA as Home Assistant
    CF->>C: Server certificate
    C->>CF: Client certificate
    Note over CF: Verified here, WAF rule blocks if invalid
    C->>CF: API request + bearer token
    CF->>HA: Forwarded via Cloudflare Tunnel
    HA-->>C: Response
```

During the TLS handshake the client verifies the server's certificate, then presents its own. With Cloudflare Tunnel, the client certificate is checked at Cloudflare's edge, not by Home Assistant, so requests without a valid certificate never reach your network. Home Assistant still checks the bearer token as usual.

## Setup

This assumes Home Assistant is exposed through [Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/). If you don't have a tunnel yet, the [Cloudflared app](https://github.com/homeassistant-apps/app-cloudflared) for Home Assistant is the easiest way to run one. It only runs the tunnel; everything below is done in the Cloudflare dashboard.

### Step 1: Create a client certificate

1. In the Cloudflare dashboard, go to **SSL/TLS > Client Certificates** and click **Add Certificate**
2. Leave the **Certificate Authority** as the Cloudflare Managed CA (bringing your own CA is Enterprise-only)
3. Let Cloudflare generate the private key, or provide your own CSR
4. Choose a **Certificate Validity** and click **Create**
5. Copy the certificate and private key into `client.pem` and `client.key`; they won't be shown again

Create one certificate per client, so you can revoke them individually.

### Step 2: Enable mTLS on your hostname

On the same **Client Certificates** page, under **Hosts**, add your Home Assistant hostname (e.g. `home-assistant.example.com`).

This only makes Cloudflare request a client certificate during the handshake. Requests without one are **not blocked** until you add the WAF rule in the next step.

### Step 3: Enforce mTLS with a WAF rule

1. Go to **Security > WAF > Custom rules** and click **Create rule**
2. Name it, e.g. "Block unverified mTLS to Home Assistant"
3. Click **Edit expression** and enter:

```
(http.host eq "home-assistant.example.com" and (not cf.tls_client_auth.cert_verified or cf.tls_client_auth.cert_revoked))
```

4. Set the action to **Block** and click **Deploy**

This blocks any request to your Home Assistant hostname where the client certificate is missing, invalid, or revoked.

### Step 4: Configure your clients

Each client needs to send the certificate and key with every request. How you do this depends on the client; for [haaska-js](https://github.com/inverse/haaska-js), see its README for the setup instructions.

To test, a request with the certificate should succeed, and one without it should get a 403:

```bash
# Allowed
curl --cert client.pem --key client.key \
  --header "Authorization: Bearer YOUR_BEARER_TOKEN" \
  https://home-assistant.example.com/api/states

# Blocked by the WAF rule
curl https://home-assistant.example.com/api/states
```

### Using the certificate in Chrome (Linux)

Bundle the certificate and key into a `.p12` file (you'll be asked to set a password):

```bash
openssl pkcs12 -export -in client.pem -inkey client.key -name mTLS -out client.p12
```

Import it under `chrome://certificate-manager`, in your local certificates.

Chrome doesn't remember which certificate you picked after a restart. To have it selected automatically, create `/etc/opt/chrome/policies/managed/mtls.json` (for Chromium: `/etc/chromium/policies/managed/mtls.json`):

```json
{
  "AutoSelectCertificateForUrls": [
    "{\"pattern\":\"https://home-assistant.example.com\",\"filter\":{\"ISSUER\":{\"CN\":\"Managed CA <your-id>\"}}}"
  ]
}
```

The `CN` is your account's Cloudflare CA name, not "Cloudflare, Inc.". This prints it:

```bash
openssl x509 -in client.pem -noout -issuer
```

Restart Chrome with `chrome://quit` and check that `chrome://policy` lists the policy.

## Revoking a certificate

If a client's certificate is compromised, go to **SSL/TLS > Client Certificates**, open the certificate and click **Revoke**. Because the WAF rule checks `cf.tls_client_auth.cert_revoked`, requests using it are blocked straight away.


## Troubleshooting

If you're testing mTLS in a browser, you may encounter issues with client certificate authentication. Some browsers don't fully support mTLS on HTTP/3. If requests are failing with certificate errors, try disabling HTTP/3 in your browser settings.
