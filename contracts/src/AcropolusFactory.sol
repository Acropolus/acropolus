// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @notice The token calls the factory makes. transferFrom, transfer and burn are only used to encode low-level calls:
///         their return data is checked by hand, so tokens that return nothing work too.
interface IFactoryToken {
    function decimals() external view returns (uint8);
    function balanceOf(address account) external view returns (uint256);
    function transferFrom(address from, address to, uint256 value) external returns (bool);
    function transfer(address to, uint256 value) external returns (bool);
    function burn(uint256 value) external;
}

/// @title AcropolusFactory
/// @notice Pays for one Acropolus App action (for now: one Claude contract review run on acropolus.com) by burning
///         a fixed amount of $ACROPOLUS: 10,000 whole tokens per call to run().
/// @dev How the site uses it:
///      1. The user approves this factory for `amount` of `token`, then calls run(ref).
///      2. ref is chosen by the website per action. For a contract review the site uses
///         keccak256(bytes("review:" + lowercase contract address)), so a burn pays for one named action only.
///      3. The website server reads the Run event from the transaction receipt (emitter = this factory, matching
///         user, ref and amount) and serves the action only once per Run id.
///
///      What run() does: pulls `amount` from the caller with transferFrom (tokens that return nothing are accepted),
///      checks that the factory received exactly `amount` (fee-on-transfer tokens revert), then calls the token's
///      own burn(uint256) on the factory's balance. If burn reverts, does not exist, or leaves the balance untouched,
///      the amount is sent to the dead address 0x000000000000000000000000000000000000dEaD instead and the event
///      says burned = false. Either way the factory ends every run holding what it held before it.
///
///      No owner, no fee, no setting, no upgrade, no withdraw, no payable function, no receive or fallback.
///      Tokens sent to this contract directly are locked here forever: nothing can move them.
///      Reentrancy: run() holds a simple lock, and the run counter moves before any token call.
contract AcropolusFactory {
    /// @notice Where the amount goes when the token cannot burn.
    address public constant DEAD = 0x000000000000000000000000000000000000dEaD;
    /// @notice Whole tokens burned per run.
    uint256 public constant WHOLE_TOKENS = 10_000;
    /// @notice The largest decimals() the constructor accepts.
    uint8 public constant MAX_DECIMALS = 30;

    /// @notice The token burned by run() ($ACROPOLUS).
    address public immutable token;
    /// @notice Base units burned per run: WHOLE_TOKENS * 10 ** token.decimals().
    uint256 public immutable amount;

    /// @notice Runs so far. Also the id of the latest run (ids start at 1).
    uint256 public runs;

    uint256 private _lock = 1;

    /// @notice One paid App action. burned is false when the dead-address fallback was used.
    event Run(address indexed user, bytes32 indexed ref, uint256 indexed id, uint256 amount, bool burned);

    /// @notice The token address has no code.
    error NoCode(address token);
    /// @notice The token reports more decimals than MAX_DECIMALS.
    error TooManyDecimals(uint8 decimals);
    /// @notice run() was entered again before it finished.
    error Reentered();
    /// @notice transferFrom reverted or returned false.
    error PullFailed();
    /// @notice The factory received a different amount than it pulled (fee-on-transfer or rebasing token).
    error WrongAmount(uint256 received, uint256 expected);
    /// @notice burn changed the factory balance by something other than the full amount.
    error BurnMismatch(uint256 balance, uint256 expected);
    /// @notice The transfer to the dead address reverted, returned false, or did not deliver the full amount.
    error DeadTransferFailed();

    constructor(address token_) {
        if (token_.code.length == 0) revert NoCode(token_);
        uint8 d = IFactoryToken(token_).decimals();
        if (d > MAX_DECIMALS) revert TooManyDecimals(d);
        token = token_;
        amount = WHOLE_TOKENS * 10 ** uint256(d);
    }

    /// @notice Burns `amount` of `token` from the caller (approve this factory first) for the action named by ref.
    /// @param ref The action this burn pays for, chosen by the website.
    /// @return id The run id, counting from 1.
    function run(bytes32 ref) external returns (uint256 id) {
        if (_lock != 1) revert Reentered();
        _lock = 2;
        id = ++runs;

        uint256 amt = amount;
        uint256 before = _balance(address(this));

        // Pull. Accepts tokens that return true and tokens that return nothing.
        (bool ok, bytes memory ret) =
            _call(abi.encodeCall(IFactoryToken.transferFrom, (msg.sender, address(this), amt)));
        if (!_succeeded(ok, ret)) revert PullFailed();
        uint256 held = _balance(address(this));
        uint256 received = held > before ? held - before : 0;
        if (received != amt) revert WrongAmount(received, amt);

        // Burn with the token's own burn(uint256). The outcome is judged by the factory balance alone.
        (ok,) = _call(abi.encodeCall(IFactoryToken.burn, (amt)));
        uint256 left = _balance(address(this));
        bool burned;
        if (ok && left == before) {
            burned = true;
        } else if (left == held) {
            // burn reverted, is missing, or did nothing: send the amount to the dead address instead.
            uint256 deadBefore = _balance(DEAD);
            (ok, ret) = _call(abi.encodeCall(IFactoryToken.transfer, (DEAD, amt)));
            if (!_succeeded(ok, ret)) revert DeadTransferFailed();
            uint256 deadAfter = _balance(DEAD);
            if (_balance(address(this)) != before || deadAfter < deadBefore || deadAfter - deadBefore != amt) {
                revert DeadTransferFailed();
            }
        } else {
            revert BurnMismatch(left, before);
        }

        emit Run(msg.sender, ref, id, amt, burned);
        _lock = 1;
    }

    function _balance(address account) private view returns (uint256) {
        return IFactoryToken(token).balanceOf(account);
    }

    function _call(bytes memory data) private returns (bool success, bytes memory ret) {
        (success, ret) = token.call(data);
    }

    /// @dev SafeERC20 rule: the call succeeded and returned either nothing (from a contract) or exactly true.
    function _succeeded(bool success, bytes memory ret) private view returns (bool) {
        if (!success) return false;
        if (ret.length == 0) return token.code.length > 0;
        return ret.length >= 32 && abi.decode(ret, (uint256)) == 1;
    }
}
