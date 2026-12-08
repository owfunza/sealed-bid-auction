#!/usr/bin/env bash
set -euo pipefail

command -v solc >/dev/null 2>&1 || { printf 'solc is required\n' >&2; exit 1; }
mkdir -p build
solc --bin --abi contracts/SealedBidAuction.sol -o build --overwrite
