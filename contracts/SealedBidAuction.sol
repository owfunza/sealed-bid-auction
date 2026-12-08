// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title BidHashing
/// @notice Hash helper shared by bidders and the auction contract.
library BidHashing {
    /// @notice Builds the commitment hash for one bidder.
    /// @param auction Address of the auction contract.
    /// @param bidder Address of the bidder.
    /// @param amount Bid amount in wei.
    /// @param salt Private random value chosen by the bidder.
    /// @return commitment The keccak256 commitment hash.
    function commitment(
        address auction,
        address bidder,
        uint256 amount,
        bytes32 salt
    ) internal pure returns (bytes32) {
        return keccak256(abi.encode(auction, bidder, amount, salt));
    }
}

/// @title SealedBidAuction
/// @notice Single-item auction with hashed commitments and a separate reveal window.
/// @dev Bidders commit to a hash during bidding and reveal with ETH during reveal.
contract SealedBidAuction {
    struct BidRecord {
        bytes32 commitment;
        uint256 amount;
        bool revealed;
        uint256 refund;
    }

    address payable public immutable beneficiary;
    uint256 public immutable biddingEnd;
    uint256 public immutable revealEnd;
    uint256 public immutable minBid;

    bool public finalized;
    bool public cancelled;
    address public highestBidder;
    uint256 public highestBid;

    mapping(address => BidRecord) private _records;
    mapping(address => bool) public hasCommitted;
    address[] private _bidders;

    event BidCommitted(address indexed bidder, bytes32 commitment);
    event BidRevealed(address indexed bidder, uint256 amount);
    event RefundCredited(address indexed bidder, uint256 amount);
    event AuctionFinalized(address indexed winner, uint256 amount);
    event AuctionCancelled(address indexed beneficiary);
    event RefundWithdrawn(address indexed bidder, uint256 amount);

    error InvalidAddress();
    error InvalidWindow();
    error InvalidMinimumBid();
    error InvalidCommitment();
    error InvalidReveal();
    error InvalidRange();
    error BiddingClosed();
    error RevealNotOpen();
    error RevealClosed();
    error SettlementNotOpen();
    error AuctionInactive();
    error AuctionNotFinalized();
    error AlreadyCommitted();
    error NoCommitment();
    error AlreadyRevealed();
    error BidBelowMinimum();
    error IncorrectDeposit();
    error NotBeneficiary();
    error NothingToWithdraw();
    error TransferFailed();
    error NoRevealedBid();

    modifier onlyBeneficiary() {
        if (msg.sender != address(beneficiary)) revert NotBeneficiary();
        _;
    }

    modifier activeAuction() {
        if (finalized || cancelled) revert AuctionInactive();
        _;
    }

    /// @notice Deploys the auction and fixes its time windows.
    /// @param beneficiary_ Address that receives the winning bid.
    /// @param biddingEnd_ Timestamp when bidding closes.
    /// @param revealEnd_ Timestamp when revealing closes.
    /// @param minBid_ Minimum accepted reveal amount in wei.
    constructor(
        address payable beneficiary_,
        uint256 biddingEnd_,
        uint256 revealEnd_,
        uint256 minBid_
    ) {
        if (beneficiary_ == address(0)) revert InvalidAddress();
        if (biddingEnd_ <= block.timestamp || revealEnd_ <= biddingEnd_) revert InvalidWindow();
        if (minBid_ == 0) revert InvalidMinimumBid();

        beneficiary = beneficiary_;
        biddingEnd = biddingEnd_;
        revealEnd = revealEnd_;
        minBid = minBid_;
    }

    /// @notice Returns the commitment hash a bidder must submit.
    /// @param bidder Address that will reveal the bid.
    /// @param amount Bid amount in wei.
    /// @param salt Private value used to hide the amount.
    /// @return The commitment hash.
    function commitmentFor(address bidder, uint256 amount, bytes32 salt) public view returns (bytes32) {
        return BidHashing.commitment(address(this), bidder, amount, salt);
    }

    /// @notice Submits a sealed bid commitment.
    /// @param commitment Hash produced by `commitmentFor`.
    function bid(bytes32 commitment) external activeAuction {
        if (block.timestamp >= biddingEnd) revert BiddingClosed();
        if (commitment == bytes32(0)) revert InvalidCommitment();
        if (hasCommitted[msg.sender]) revert AlreadyCommitted();

        hasCommitted[msg.sender] = true;
        _records[msg.sender].commitment = commitment;
        _bidders.push(msg.sender);

        emit BidCommitted(msg.sender, commitment);
    }

    /// @notice Reveals a sealed bid and deposits its amount.
    /// @param amount Bid amount in wei.
    /// @param salt Private value used in the commitment.
    function reveal(uint256 amount, bytes32 salt) external payable activeAuction {
        if (block.timestamp < biddingEnd) revert RevealNotOpen();
        if (block.timestamp >= revealEnd) revert RevealClosed();
        if (!hasCommitted[msg.sender]) revert NoCommitment();

        BidRecord storage record = _records[msg.sender];
        if (record.revealed) revert AlreadyRevealed();
        if (amount < minBid) revert BidBelowMinimum();
        if (msg.value != amount) revert IncorrectDeposit();

        bytes32 expected = BidHashing.commitment(address(this), msg.sender, amount, salt);
        if (expected != record.commitment) revert InvalidReveal();

        record.revealed = true;
        record.amount = amount;

        if (amount > highestBid) {
            if (highestBidder != address(0)) {
                _records[highestBidder].refund += highestBid;
                emit RefundCredited(highestBidder, highestBid);
            }
            highestBidder = msg.sender;
            highestBid = amount;
        } else {
            record.refund += amount;
            emit RefundCredited(msg.sender, amount);
        }

        emit BidRevealed(msg.sender, amount);
    }

    /// @notice Finalizes the auction and pays the beneficiary.
    function finalize() external activeAuction {
        if (block.timestamp < revealEnd) revert SettlementNotOpen();
        if (highestBidder == address(0)) revert NoRevealedBid();

        finalized = true;
        uint256 amount = highestBid;
        (bool ok, ) = beneficiary.call{value: amount}('');
        if (!ok) revert TransferFailed();

        emit AuctionFinalized(highestBidder, amount);
    }

    /// @notice Cancels the auction and enables refunds.
    function cancel() external onlyBeneficiary activeAuction {
        cancelled = true;

        if (highestBidder != address(0)) {
            _records[highestBidder].refund += highestBid;
            emit RefundCredited(highestBidder, highestBid);
            highestBid = 0;
            highestBidder = address(0);
        }

        emit AuctionCancelled(msg.sender);
    }

    /// @notice Withdraws a credited refund after finalization or cancellation.
    function withdraw() external {
        if (!finalized && !cancelled) revert AuctionNotFinalized();

        uint256 amount = _records[msg.sender].refund;
        if (amount == 0) revert NothingToWithdraw();

        _records[msg.sender].refund = 0;
        (bool ok, ) = payable(msg.sender).call{value: amount}('');
        if (!ok) revert TransferFailed();

        emit RefundWithdrawn(msg.sender, amount);
    }

    /// @notice Returns the number of addresses that submitted commitments.
    function bidderCount() external view returns (uint256) {
        return _bidders.length;
    }

    /// @notice Returns one committed bidder by index.
    /// @param index Position in the bidder list.
    function bidderAt(uint256 index) external view returns (address) {
        if (index >= _bidders.length) revert InvalidRange();
        return _bidders[index];
    }

    /// @notice Returns a paginated slice of committed bidders.
    /// @param offset First index to return.
    /// @param limit Maximum number of entries to return.
    function getBidderSlice(uint256 offset, uint256 limit) external view returns (address[] memory page) {
        uint256 total = _bidders.length;
        if (offset >= total || limit == 0) revert InvalidRange();

        uint256 end = offset + limit;
        if (end > total) end = total;

        page = new address[](end - offset);
        for (uint256 i = offset; i < end; i++) {
            page[i - offset] = _bidders[i];
        }
    }

    /// @notice Returns the stored record for one bidder.
    /// @param bidder Address to inspect.
    function getRecord(address bidder) external view returns (BidRecord memory) {
        return _records[bidder];
    }

    /// @notice Returns the refund currently available to one bidder.
    /// @param bidder Address to inspect.
    function previewRefund(address bidder) external view returns (uint256) {
        return _records[bidder].refund;
    }

    /// @notice Verifies a commitment against a proposed amount and salt.
    /// @param bidder Address that submitted the commitment.
    /// @param amount Proposed bid amount.
    /// @param salt Proposed salt.
    /// @param commitment Commitment hash to compare.
    function verifyCommitment(
        address bidder,
        uint256 amount,
        bytes32 salt,
        bytes32 commitment
    ) external view returns (bool) {
        return commitmentFor(bidder, amount, salt) == commitment;
    }

    /// @notice Summarizes the auction windows and settlement state.
    /// @return biddingOpen True while commitments are accepted.
    /// @return revealOpen True while reveals are accepted.
    /// @return settlementOpen True once finalization is allowed.
    /// @return isFinalized True after a successful finalization.
    /// @return isCancelled True after the beneficiary cancels.
    function auctionState()
        external
        view
        returns (
            bool biddingOpen,
            bool revealOpen,
            bool settlementOpen,
            bool isFinalized,
            bool isCancelled
        )
    {
        biddingOpen = !finalized && !cancelled && block.timestamp < biddingEnd;
        revealOpen = !finalized && !cancelled && block.timestamp >= biddingEnd && block.timestamp < revealEnd;
        settlementOpen = !finalized && !cancelled && block.timestamp >= revealEnd;
        isFinalized = finalized;
        isCancelled = cancelled;
    }
}
