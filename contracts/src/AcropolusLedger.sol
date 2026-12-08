// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @title AcropolusLedger
/// @notice Immutable public record of audit verdicts and decision-log anchors.
/// @dev No owner, no fee, no upgrade path, no payable function, no external call.
///      Anyone may write; trust is by attester address (msg.sender).
contract AcropolusLedger {
    /// @notice Verdict value: the audit found nothing blocking.
    uint8 public constant SHIP = 1;
    /// @notice Verdict value: the audit found blocking issues or was not conclusive.
    uint8 public constant NOT_YET = 2;
    /// @notice Maximum byte length of a uri string.
    uint256 public constant MAX_URI_BYTES = 256;
    /// @notice Contract version.
    string public constant VERSION = "1";

    /// @notice Latest verdict stored for an (attester, target) pair.
    struct Record {
        bytes32 codehash;
        bytes32 reportHash;
        uint64 timestamp;
        uint64 block;
        uint64 id;
        uint32 critical;
        uint32 high;
        uint8 verdict;
    }

    /// @notice Latest anchor stored for an attester.
    struct Anchor {
        bytes32 root;
        uint64 count;
        uint64 timestamp;
        uint64 block;
        uint64 id;
    }

    /// @notice A verdict was recorded.
    event Verdict(
        uint256 indexed id,
        address indexed attester,
        address indexed target,
        bytes32 codehash,
        uint8 verdict,
        bytes32 reportHash,
        uint32 critical,
        uint32 high,
        string uri
    );

    /// @notice A decision-log root was anchored.
    event Anchored(uint256 indexed id, address indexed attester, bytes32 root, uint64 count, string uri);

    /// @notice Verdict is neither 1 (SHIP) nor 2 (NOT YET).
    error InvalidVerdict(uint8 verdict);
    /// @notice Target address is zero.
    error ZeroTarget();
    /// @notice Report hash or anchor root is zero.
    error ZeroHash();
    /// @notice The uri is longer than 256 bytes.
    error UriTooLong(uint256 length);
    /// @notice A SHIP verdict cannot list critical or high findings.
    error ShipWithBlockingFindings(uint32 critical, uint32 high);
    /// @notice Anchor count is zero.
    error ZeroCount();
    /// @notice Anchor count is lower than the attester's previous anchored count.
    error CountDecreased(uint64 previous, uint64 provided);

    uint256 private _records;
    uint256 private _anchors;

    mapping(address attester => mapping(address target => Record)) private _latest;
    mapping(address attester => Anchor) private _latestAnchor;

    /// @notice Record a verdict for a target; stores the latest per (msg.sender, target).
    /// @param target Contract the audit refers to (non-zero).
    /// @param codehash Hash of the audited runtime code (or source bundle) at audit time.
    /// @param verdict 1 = SHIP, 2 = NOT YET.
    /// @param reportHash Hash of the full report (non-zero).
    /// @param critical Count of critical findings (must be 0 for SHIP).
    /// @param high Count of high findings (must be 0 for SHIP).
    /// @param uri Optional pointer to the report, at most 256 bytes.
    /// @return id Global sequence number of this record, starting at 1.
    function record(
        address target,
        bytes32 codehash,
        uint8 verdict,
        bytes32 reportHash,
        uint32 critical,
        uint32 high,
        string calldata uri
    ) external returns (uint256 id) {
        if (verdict != SHIP && verdict != NOT_YET) revert InvalidVerdict(verdict);
        if (target == address(0)) revert ZeroTarget();
        if (reportHash == bytes32(0)) revert ZeroHash();
        if (bytes(uri).length > MAX_URI_BYTES) revert UriTooLong(bytes(uri).length);
        if (verdict == SHIP && (critical != 0 || high != 0)) revert ShipWithBlockingFindings(critical, high);

        id = ++_records;
        _latest[msg.sender][target] = Record({
            codehash: codehash,
            reportHash: reportHash,
            timestamp: uint64(block.timestamp),
            block: uint64(block.number),
            id: uint64(id),
            critical: critical,
            high: high,
            verdict: verdict
        });
        emit Verdict(id, msg.sender, target, codehash, verdict, reportHash, critical, high, uri);
    }

    /// @notice Anchor the hash-chain root of a local decision log; stores the latest per msg.sender.
    /// @param root Root (head) hash of the log (non-zero).
    /// @param count Number of log entries covered (non-zero, never lower than the previous anchor).
    /// @param uri Optional pointer, at most 256 bytes.
    /// @return id Global sequence number of this anchor, starting at 1.
    function anchor(bytes32 root, uint64 count, string calldata uri) external returns (uint256 id) {
        if (root == bytes32(0)) revert ZeroHash();
        if (count == 0) revert ZeroCount();
        if (bytes(uri).length > MAX_URI_BYTES) revert UriTooLong(bytes(uri).length);
        uint64 previous = _latestAnchor[msg.sender].count;
        if (count < previous) revert CountDecreased(previous, count);

        id = ++_anchors;
        _latestAnchor[msg.sender] = Anchor({
            root: root,
            count: count,
            timestamp: uint64(block.timestamp),
            block: uint64(block.number),
            id: uint64(id)
        });
        emit Anchored(id, msg.sender, root, count, uri);
    }

    /// @notice Latest verdict an attester recorded for a target (all zero if none).
    function latest(address attester, address target) external view returns (Record memory) {
        return _latest[attester][target];
    }

    /// @notice Latest anchor of an attester (all zero if none).
    function latestAnchor(address attester) external view returns (Anchor memory) {
        return _latestAnchor[attester];
    }

    /// @notice Total number of verdicts ever recorded.
    function records() external view returns (uint256) {
        return _records;
    }

    /// @notice Total number of anchors ever written.
    function anchors() external view returns (uint256) {
        return _anchors;
    }
}
