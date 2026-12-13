# Deployment checklist

## Before deployment

- Confirm `biddingEnd` and `revealEnd` are future timestamps.
- Confirm `revealEnd` is later than `biddingEnd`.
- Confirm `minBid` is greater than zero.
- Confirm the beneficiary address can receive ETH.
- Publish the exact commitment formula used by `commitmentFor`.

## Deployment

1. Compile with `./scripts/compile.sh`.
2. Deploy `SealedBidAuction` with the four constructor arguments.
3. Record the deployed address and the two window timestamps.
4. Share the ABI and commitment formula with bidders.

## After deployment

- Verify `auctionState()` returns the expected window flags.
- Verify `commitmentFor` matches an independently computed hash.
- Confirm `bidderCount()` increases after the first commitment.
- Confirm `finalize()` reverts before `revealEnd`.
- Confirm `cancel()` is callable only by the beneficiary.

## Settlement checks

- Finalize only after the reveal window closes.
- Confirm the winner and amount from `AuctionFinalized`.
- Confirm losing bidders can call `withdraw()`.
- Confirm a cancelled auction credits the leading bidder before refunds.
