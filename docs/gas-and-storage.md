# Gas and storage notes

The auction stores one `BidRecord` per address that commits. The record is written once during bidding and updated during reveal.

## Storage layout

- `beneficiary`, `biddingEnd`, `revealEnd`, and `minBid` are immutable.
- `finalized` and `cancelled` are single-slot booleans.
- `highestBidder` and `highestBid` track the leading revealed bid.
- `_records` maps bidder addresses to commitment, amount, reveal flag, and refund.
- `_bidders` preserves commitment order for view pagination.

## Write paths

`bid` writes the commitment, the committed flag, and appends to `_bidders`.
`reveal` writes the amount, reveal flag, and either a refund credit or new highest bid.
`withdraw` clears the refund before transferring value.

## View helpers

`commitmentFor` and `verifyCommitment` recompute the hash without storage writes.
`getBidderSlice` bounds the loop by the requested page size.
`auctionState` reports all window flags in one call.

## Operational notes

Reveals require `msg.value == amount`; the contract does not accept partial deposits.
Refunds are pull-based so a failing recipient cannot block finalization.
