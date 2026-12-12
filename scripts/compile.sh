#!/usr/bin/env bash
set -euo pipefail

command -v solc >/dev/null 2>&1 || { printf 'solc is required\n' >&2; exit 1; }
mkdir -p build
solc --version
solc --optimize --bin --abi contracts/SealedBidAuction.sol -o build --overwrite
printf 'artifacts written to build\n'
