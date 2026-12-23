#!/usr/bin/env bash
# Run before every store build (Xcode archive, Play bundle). The `.env` file is not in git and
# is baked into the app at build time, so each machine's copy decides whether payments work.
# A missing key made an Android build say "Card payments are not set up" (Dec 2026).
#
#   tool/check_release_env.sh            # checks .env in the app folder
#   tool/check_release_env.sh android    # also notes the Google Pay switch
set -euo pipefail
cd "$(dirname "$0")/.."

fail=0
value() { grep -E "^$1=" .env 2>/dev/null | head -1 | cut -d= -f2- | tr -d '[:space:]"' || true; }

if [[ ! -f .env ]]; then
  echo "✗ .env is missing in $(pwd)"; exit 1
fi

pk="$(value STRIPE_PUBLISHABLE_KEY)"
merchant="$(value STRIPE_MERCHANT_IDENTIFIER)"
gpay="$(value GOOGLE_PAY_ENABLED)"
api="$(value NEXT_PUBLIC_API_URL)"

if [[ -z "$pk" ]]; then
  echo "✗ STRIPE_PUBLISHABLE_KEY is empty: no payment would work in this build"; fail=1
elif [[ "$pk" == pk_test_* ]]; then
  echo "✗ STRIPE_PUBLISHABLE_KEY is a TEST key (pk_test_…): store builds need pk_live_…"; fail=1
elif [[ "$pk" != pk_live_* ]]; then
  echo "✗ STRIPE_PUBLISHABLE_KEY doesn't look like a Stripe key"; fail=1
else
  echo "✓ Stripe live publishable key"
fi

for secret in sk_live_ sk_test_ rk_live_ whsec_; do
  if grep -q "$secret" .env; then echo "✗ .env contains a SECRET key ($secret…): remove it, it would ship inside the app"; fail=1; fi
done

expected="$(grep -A2 'com.apple.developer.in-app-payments' ios/Runner/Runner.entitlements | grep -o 'merchant\.[^<]*' | head -1)"
if [[ -z "$merchant" ]]; then
  echo "✗ STRIPE_MERCHANT_IDENTIFIER is empty: Apple Pay would be off"; fail=1
elif [[ "$merchant" != "$expected" ]]; then
  echo "✗ STRIPE_MERCHANT_IDENTIFIER ($merchant) doesn't match the Apple Pay entitlement ($expected)"; fail=1
else
  echo "✓ Apple Pay merchant id $merchant"
fi

if [[ "$gpay" == "true" ]]; then
  echo "✓ Google Pay on (only once Google approved the app in the Pay & Wallet Console)"
else
  echo "• Google Pay off (GOOGLE_PAY_ENABLED is not true): Android offers card only"
fi

if [[ -n "$api" && "$api" != https://api.studio-3.co* ]]; then
  echo "✗ NEXT_PUBLIC_API_URL is $api, not the production API"; fail=1
fi

if [[ $fail -ne 0 ]]; then echo; echo "Fix .env before building for the stores."; exit 1; fi
echo; echo "OK to build."
