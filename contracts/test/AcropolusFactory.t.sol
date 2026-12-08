// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test, Vm} from "forge-std/Test.sol";
import {AcropolusFactory} from "../src/AcropolusFactory.sol";

/// @notice Plain 18-or-any-decimal ERC20 with no burn and no fallback (mock b when used alone).
contract MockToken {
    string public name;
    string public symbol;
    uint8 public decimals;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    constructor(string memory n, string memory s, uint8 d) {
        name = n;
        symbol = s;
        decimals = d;
    }

    function mint(address to, uint256 v) external {
        totalSupply += v;
        balanceOf[to] += v;
    }

    function approve(address spender, uint256 v) external returns (bool) {
        allowance[msg.sender][spender] = v;
        return true;
    }

    function transfer(address to, uint256 v) external virtual returns (bool) {
        _move(msg.sender, to, v);
        return true;
    }

    function transferFrom(address from, address to, uint256 v) external virtual returns (bool) {
        _spend(from, v);
        _move(from, to, v);
        return true;
    }

    function _spend(address from, uint256 v) internal {
        uint256 a = allowance[from][msg.sender];
        require(a >= v, "allowance");
        if (a != type(uint256).max) allowance[from][msg.sender] = a - v;
    }

    function _move(address from, address to, uint256 v) internal virtual {
        require(balanceOf[from] >= v, "balance");
        balanceOf[from] -= v;
        balanceOf[to] += v;
    }

    function _burn(address from, uint256 v) internal {
        require(balanceOf[from] >= v, "balance");
        balanceOf[from] -= v;
        totalSupply -= v;
    }
}

/// @notice (a) Montra-style token: burn(uint256) destroys the caller's own tokens, no burnFrom.
contract MockBurnable is MockToken {
    constructor(uint8 d) MockToken("Burnable", "BRN", d) {}

    function burn(uint256 v) external {
        _burn(msg.sender, v);
    }
}

/// @notice (c) USDT-style token: transfer and transferFrom return nothing. burn exists only when hasBurn.
contract MockNoReturn is MockToken {
    bool public immutable hasBurn;

    constructor(bool b) MockToken("NoReturn", "NRT", 18) {
        hasBurn = b;
    }

    function transfer(address to, uint256 v) external override returns (bool) {
        _move(msg.sender, to, v);
        assembly {
            return(0, 0)
        }
    }

    function transferFrom(address from, address to, uint256 v) external override returns (bool) {
        _spend(from, v);
        _move(from, to, v);
        assembly {
            return(0, 0)
        }
    }

    function burn(uint256 v) external {
        require(hasBurn, "no burn");
        _burn(msg.sender, v);
    }
}

/// @notice (d) Fee-on-transfer token: 1% of every transfer is destroyed on the way.
contract MockFeeOnTransfer is MockBurnable {
    constructor() MockBurnable(18) {}

    function _move(address from, address to, uint256 v) internal override {
        require(balanceOf[from] >= v, "balance");
        uint256 fee = v / 100;
        balanceOf[from] -= v;
        balanceOf[to] += v - fee;
        totalSupply -= fee;
    }
}

/// @notice transferFrom returns false instead of reverting.
contract MockReturnsFalse is MockBurnable {
    constructor() MockBurnable(18) {}

    function transferFrom(address, address, uint256) external pure override returns (bool) {
        return false;
    }
}

/// @notice Has a fallback that accepts any call, so burn(uint256) "succeeds" while doing nothing.
contract MockNoopFallback is MockToken {
    constructor() MockToken("Noop", "NOP", 18) {}

    fallback() external {}
}

/// @notice burn destroys only half of what it is asked to.
contract MockHalfBurn is MockToken {
    constructor() MockToken("Half", "HLF", 18) {}

    function burn(uint256 v) external {
        _burn(msg.sender, v / 2);
    }
}

/// @notice No burn, and transfers to the dead address deliver only half.
contract MockDeadTax is MockToken {
    constructor() MockToken("DeadTax", "DTX", 18) {}

    function _move(address from, address to, uint256 v) internal override {
        require(balanceOf[from] >= v, "balance");
        uint256 give = to == address(0xdEaD) ? v / 2 : v;
        balanceOf[from] -= v;
        balanceOf[to] += give;
        totalSupply -= v - give;
    }
}

/// @notice transferFrom calls back into the factory (a hook token) and keeps the inner call's revert data.
contract MockReentrant is MockBurnable {
    AcropolusFactory public target;
    bytes public innerError;
    bool public innerTried;

    constructor() MockBurnable(18) {}

    function setTarget(AcropolusFactory f) external {
        target = f;
    }

    function transferFrom(address from, address to, uint256 v) external override returns (bool) {
        if (address(target) != address(0) && !innerTried) {
            innerTried = true;
            try target.run(bytes32("inner")) {}
            catch (bytes memory err) {
                innerError = err;
            }
        }
        _spend(from, v);
        _move(from, to, v);
        return true;
    }
}

/// @notice decimals() answers a fixed value (only for constructor checks).
contract MockDecimals {
    uint8 public immutable decimals;

    constructor(uint8 d) {
        decimals = d;
    }
}

contract AcropolusFactoryTest is Test {
    event Run(address indexed user, bytes32 indexed ref, uint256 indexed id, uint256 amount, bool burned);

    address constant DEAD = 0x000000000000000000000000000000000000dEaD;
    address alice = address(0xA11CE);
    address bob = address(0xB0B);
    bytes32 refA = keccak256("review:0x2d73997d92dacbba952745313c603a2d983eb933");
    bytes32 refB = keccak256("review:0xbff27bf8a6b2973e8acd3e42a43f45bc139ba01a");

    MockBurnable a;
    AcropolusFactory f;

    function setUp() public {
        a = new MockBurnable(18);
        f = new AcropolusFactory(address(a));
    }

    function _fund(MockToken t, AcropolusFactory fac, address who, uint256 v) internal {
        t.mint(who, v);
        vm.prank(who);
        t.approve(address(fac), v);
    }

    // ------------------------------------------------------------------------------------------------
    // constructor
    // ------------------------------------------------------------------------------------------------

    function test_constructor_18_decimals() public view {
        assertEq(f.token(), address(a));
        assertEq(f.amount(), 10_000e18);
        assertEq(f.runs(), 0);
        assertEq(f.DEAD(), DEAD);
        assertEq(f.WHOLE_TOKENS(), 10_000);
        assertEq(f.MAX_DECIMALS(), 30);
    }

    function test_constructor_6_decimals() public {
        MockBurnable six = new MockBurnable(6);
        AcropolusFactory f6 = new AcropolusFactory(address(six));
        assertEq(f6.amount(), 10_000e6);

        _fund(six, f6, alice, 10_000e6);
        vm.prank(alice);
        f6.run(refA);
        assertEq(six.totalSupply(), 0);
        assertEq(six.balanceOf(alice), 0);
    }

    function test_constructor_0_and_30_decimals() public {
        assertEq(new AcropolusFactory(address(new MockDecimals(0))).amount(), 10_000);
        assertEq(new AcropolusFactory(address(new MockDecimals(30))).amount(), 10_000 * 1e30);
    }

    function test_constructor_refuses_31_decimals() public {
        address t = address(new MockDecimals(31));
        vm.expectRevert(abi.encodeWithSelector(AcropolusFactory.TooManyDecimals.selector, uint8(31)));
        new AcropolusFactory(t);
    }

    function test_constructor_refuses_no_code() public {
        vm.expectRevert(abi.encodeWithSelector(AcropolusFactory.NoCode.selector, address(0)));
        new AcropolusFactory(address(0));
        vm.expectRevert(abi.encodeWithSelector(AcropolusFactory.NoCode.selector, alice));
        new AcropolusFactory(alice);
    }

    function test_constructor_refuses_no_decimals() public {
        // A contract that does not answer decimals() at all.
        address t = address(new AcropolusFactory(address(a)));
        vm.expectRevert();
        new AcropolusFactory(t);
    }

    function testFuzz_constructor_decimals(uint8 d) public {
        address t = address(new MockDecimals(d));
        if (d > 30) {
            vm.expectRevert(abi.encodeWithSelector(AcropolusFactory.TooManyDecimals.selector, d));
            new AcropolusFactory(t);
        } else {
            assertEq(new AcropolusFactory(t).amount(), 10_000 * 10 ** uint256(d));
        }
    }

    // ------------------------------------------------------------------------------------------------
    // (a) token with burn(uint256)
    // ------------------------------------------------------------------------------------------------

    function test_run_burns_with_event_and_id() public {
        _fund(a, f, alice, 25_000e18);
        uint256 supply = a.totalSupply();

        vm.expectEmit(true, true, true, true, address(f));
        emit Run(alice, refA, 1, 10_000e18, true);
        vm.prank(alice);
        uint256 id = f.run(refA);

        assertEq(id, 1);
        assertEq(f.runs(), 1);
        assertEq(supply - a.totalSupply(), 10_000e18);
        assertEq(a.balanceOf(alice), 15_000e18);
        assertEq(a.balanceOf(address(f)), 0);
        assertEq(a.balanceOf(DEAD), 0);
        assertEq(a.allowance(alice, address(f)), 15_000e18);
    }

    function test_ids_are_sequential_across_users() public {
        _fund(a, f, alice, 20_000e18);
        _fund(a, f, bob, 10_000e18);

        vm.prank(alice);
        assertEq(f.run(refA), 1);

        vm.expectEmit(true, true, true, true, address(f));
        emit Run(bob, refB, 2, 10_000e18, true);
        vm.prank(bob);
        assertEq(f.run(refB), 2);

        // the same ref may be paid again: the server serves each Run id once
        vm.expectEmit(true, true, true, true, address(f));
        emit Run(alice, refA, 3, 10_000e18, true);
        vm.prank(alice);
        assertEq(f.run(refA), 3);

        assertEq(f.runs(), 3);
        assertEq(a.totalSupply(), 0);
    }

    function test_run_event_topics_match_the_server_check() public {
        _fund(a, f, alice, 10_000e18);
        vm.recordLogs();
        vm.prank(alice);
        f.run(refA);
        Vm.Log[] memory logs = vm.getRecordedLogs();
        Vm.Log memory r = logs[logs.length - 1];
        assertEq(r.emitter, address(f));
        assertEq(r.topics.length, 4);
        assertEq(r.topics[0], keccak256("Run(address,bytes32,uint256,uint256,bool)"));
        assertEq(r.topics[0], AcropolusFactory.Run.selector);
        assertEq(r.topics[1], bytes32(uint256(uint160(alice))));
        assertEq(r.topics[2], refA);
        assertEq(r.topics[3], bytes32(uint256(1)));
        (uint256 amt, bool burned) = abi.decode(r.data, (uint256, bool));
        assertEq(amt, 10_000e18);
        assertTrue(burned);
    }

    function test_donation_stays_and_does_not_break_runs() public {
        a.mint(address(f), 7e18); // sent to the factory directly
        _fund(a, f, alice, 10_000e18);
        vm.prank(alice);
        f.run(refA);
        assertEq(a.balanceOf(address(f)), 7e18);
        assertEq(a.totalSupply(), 7e18);
    }

    function testFuzz_supply_drops_by_amount_per_run(uint8 n, address user, bytes32 ref) public {
        vm.assume(user != address(0) && user != address(f) && user != DEAD);
        uint256 runsWanted = bound(n, 1, 20);
        uint256 amt = f.amount();
        _fund(a, f, user, amt * runsWanted + 1);

        for (uint256 i = 1; i <= runsWanted; ++i) {
            uint256 supply = a.totalSupply();
            uint256 bal = a.balanceOf(user);
            vm.prank(user);
            uint256 id = f.run(ref);
            assertEq(id, i);
            assertEq(supply - a.totalSupply(), amt);
            assertEq(bal - a.balanceOf(user), amt);
            assertEq(a.balanceOf(address(f)), 0);
        }
        assertEq(f.runs(), runsWanted);
        assertEq(a.totalSupply(), 1);
        assertEq(a.balanceOf(DEAD), 0);
    }

    // ------------------------------------------------------------------------------------------------
    // (b) token without burn: dead-address fallback
    // ------------------------------------------------------------------------------------------------

    function test_no_burn_falls_back_to_dead() public {
        MockToken b = new MockToken("NoBurn", "NBR", 18);
        AcropolusFactory fb = new AcropolusFactory(address(b));
        _fund(b, fb, alice, 10_000e18);

        vm.expectEmit(true, true, true, true, address(fb));
        emit Run(alice, refA, 1, 10_000e18, false);
        vm.prank(alice);
        assertEq(fb.run(refA), 1);

        assertEq(b.balanceOf(DEAD), 10_000e18);
        assertEq(b.balanceOf(address(fb)), 0);
        assertEq(b.balanceOf(alice), 0);
        assertEq(b.totalSupply(), 10_000e18);
    }

    function test_noop_burn_falls_back_to_dead() public {
        MockNoopFallback t = new MockNoopFallback();
        AcropolusFactory ft = new AcropolusFactory(address(t));
        _fund(t, ft, alice, 10_000e18);

        vm.expectEmit(true, true, true, true, address(ft));
        emit Run(alice, refA, 1, 10_000e18, false);
        vm.prank(alice);
        ft.run(refA);
        assertEq(t.balanceOf(DEAD), 10_000e18);
        assertEq(t.balanceOf(address(ft)), 0);
    }

    function test_partial_burn_reverts() public {
        MockHalfBurn t = new MockHalfBurn();
        AcropolusFactory ft = new AcropolusFactory(address(t));
        _fund(t, ft, alice, 10_000e18);
        vm.expectRevert(abi.encodeWithSelector(AcropolusFactory.BurnMismatch.selector, 5_000e18, uint256(0)));
        vm.prank(alice);
        ft.run(refA);
    }

    function test_taxed_dead_transfer_reverts() public {
        MockDeadTax t = new MockDeadTax();
        AcropolusFactory ft = new AcropolusFactory(address(t));
        _fund(t, ft, alice, 10_000e18);
        vm.expectRevert(AcropolusFactory.DeadTransferFailed.selector);
        vm.prank(alice);
        ft.run(refA);
    }

    // ------------------------------------------------------------------------------------------------
    // (c) transferFrom returns nothing
    // ------------------------------------------------------------------------------------------------

    function test_no_return_token_with_burn() public {
        MockNoReturn t = new MockNoReturn(true);
        AcropolusFactory ft = new AcropolusFactory(address(t));
        _fund(t, ft, alice, 10_000e18);

        vm.expectEmit(true, true, true, true, address(ft));
        emit Run(alice, refA, 1, 10_000e18, true);
        vm.prank(alice);
        ft.run(refA);
        assertEq(t.totalSupply(), 0);
        assertEq(t.balanceOf(address(ft)), 0);
    }

    function test_no_return_token_without_burn() public {
        MockNoReturn t = new MockNoReturn(false);
        AcropolusFactory ft = new AcropolusFactory(address(t));
        _fund(t, ft, alice, 10_000e18);

        vm.expectEmit(true, true, true, true, address(ft));
        emit Run(alice, refA, 1, 10_000e18, false);
        vm.prank(alice);
        ft.run(refA);
        assertEq(t.balanceOf(DEAD), 10_000e18);
        assertEq(t.balanceOf(address(ft)), 0);
    }

    function test_returns_false_reverts() public {
        MockReturnsFalse t = new MockReturnsFalse();
        AcropolusFactory ft = new AcropolusFactory(address(t));
        _fund(t, ft, alice, 10_000e18);
        vm.expectRevert(AcropolusFactory.PullFailed.selector);
        vm.prank(alice);
        ft.run(refA);
    }

    // ------------------------------------------------------------------------------------------------
    // (d) fee-on-transfer token
    // ------------------------------------------------------------------------------------------------

    function test_fee_on_transfer_reverts() public {
        MockFeeOnTransfer t = new MockFeeOnTransfer();
        AcropolusFactory ft = new AcropolusFactory(address(t));
        _fund(t, ft, alice, 20_000e18);
        vm.expectRevert(abi.encodeWithSelector(AcropolusFactory.WrongAmount.selector, 9_900e18, 10_000e18));
        vm.prank(alice);
        ft.run(refA);
        assertEq(ft.runs(), 0);
        assertEq(t.balanceOf(alice), 20_000e18);
    }

    // ------------------------------------------------------------------------------------------------
    // (e) allowance and balance
    // ------------------------------------------------------------------------------------------------

    function test_insufficient_allowance_reverts() public {
        a.mint(alice, 10_000e18);
        vm.prank(alice);
        a.approve(address(f), 10_000e18 - 1);
        vm.expectRevert(AcropolusFactory.PullFailed.selector);
        vm.prank(alice);
        f.run(refA);
        assertEq(f.runs(), 0);
    }

    function test_no_approval_reverts() public {
        a.mint(alice, 10_000e18);
        vm.expectRevert(AcropolusFactory.PullFailed.selector);
        vm.prank(alice);
        f.run(refA);
    }

    function test_insufficient_balance_reverts() public {
        _fund(a, f, alice, 10_000e18 - 1);
        vm.prank(alice);
        a.approve(address(f), type(uint256).max);
        vm.expectRevert(AcropolusFactory.PullFailed.selector);
        vm.prank(alice);
        f.run(refA);
        assertEq(f.runs(), 0);
        assertEq(a.totalSupply(), 10_000e18 - 1);
    }

    function test_failed_run_does_not_use_an_id() public {
        a.mint(alice, 10_000e18);
        vm.prank(alice);
        vm.expectRevert(AcropolusFactory.PullFailed.selector);
        f.run(refA);
        _fund(a, f, bob, 10_000e18);
        vm.prank(bob);
        assertEq(f.run(refB), 1);
    }

    // ------------------------------------------------------------------------------------------------
    // reentrancy and HYPE
    // ------------------------------------------------------------------------------------------------

    function test_reentry_refused() public {
        MockReentrant t = new MockReentrant();
        AcropolusFactory ft = new AcropolusFactory(address(t));
        t.setTarget(ft);
        _fund(t, ft, alice, 20_000e18);

        vm.expectEmit(true, true, true, true, address(ft));
        emit Run(alice, refA, 1, 10_000e18, true);
        vm.prank(alice);
        ft.run(refA);

        assertTrue(t.innerTried());
        assertEq(t.innerError(), abi.encodeWithSelector(AcropolusFactory.Reentered.selector));
        assertEq(ft.runs(), 1);
        assertEq(t.balanceOf(alice), 10_000e18);
        assertEq(t.totalSupply(), 10_000e18);
    }

    function test_refuses_hype() public {
        vm.deal(alice, 1 ether);
        vm.prank(alice);
        (bool ok,) = address(f).call{value: 1}("");
        assertFalse(ok);
        _fund(a, f, alice, 10_000e18);
        vm.prank(alice);
        (ok,) = address(f).call{value: 1}(abi.encodeCall(AcropolusFactory.run, (refA)));
        assertFalse(ok);
        assertEq(address(f).balance, 0);
        assertEq(f.runs(), 0);
    }

    function test_unknown_selector_reverts() public {
        (bool ok,) = address(f).call(abi.encodeWithSignature("withdraw()"));
        assertFalse(ok);
    }
}
