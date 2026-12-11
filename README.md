# sealed-bid-auction

A single-item sealed-bid auction. Bidders commit to
`keccak256(abi.encode(address(this), bidder, amount, salt))` while bidding is open, then reveal the amount and salt with matching ETH during the reveal window.

The highest revealed bid wins after the reveal window. Losing deposits and cancelled auctions remain withdrawable through `withdraw()`.

```sh
./scripts/compile.sh
```
