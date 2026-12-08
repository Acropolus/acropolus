// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {AcropolusLedger} from "../src/AcropolusLedger.sol";

contract AcropolusLedgerTest is Test {
    AcropolusLedger l;
    address alice = address(0xA11CE);
    address bob = address(0xB0B);
    address target = address(0x7A17);
    bytes32 ch = keccak256("code");
    bytes32 rh = keccak256("report");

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
    event Anchored(uint256 indexed id, address indexed attester, bytes32 root, uint64 count, string uri);

    function setUp() public {
        l = new AcropolusLedger();
    }

    function test_version_and_constants() public view {
        assertEq(l.VERSION(), "1");
        assertEq(l.SHIP(), 1);
        assertEq(l.NOT_YET(), 2);
        assertEq(l.MAX_URI_BYTES(), 256);
        assertEq(l.records(), 0);
        assertEq(l.anchors(), 0);
    }

    function test_record_ship() public {
        vm.warp(1000);
        vm.roll(77);
        vm.expectEmit(true, true, true, true);
        emit Verdict(1, alice, target, ch, 1, rh, 0, 0, "ipfs://x");
        vm.prank(alice);
        uint256 id = l.record(target, ch, 1, rh, 0, 0, "ipfs://x");
        assertEq(id, 1);
        assertEq(l.records(), 1);
        AcropolusLedger.Record memory r = l.latest(alice, target);
        assertEq(r.codehash, ch);
        assertEq(r.reportHash, rh);
        assertEq(r.verdict, 1);
        assertEq(r.critical, 0);
        assertEq(r.high, 0);
        assertEq(r.timestamp, 1000);
        assertEq(r.block, 77);
        assertEq(r.id, 1);
    }

    function test_record_not_yet_with_findings_and_overwrite() public {
        vm.startPrank(alice);
        l.record(target, ch, 2, rh, 3, 4, "");
        vm.expectEmit(true, true, true, true);
        emit Verdict(2, alice, target, ch, 1, rh, 0, 0, "");
        l.record(target, ch, 1, rh, 0, 0, "");
        vm.stopPrank();
        AcropolusLedger.Record memory r = l.latest(alice, target);
        assertEq(r.verdict, 1);
        assertEq(r.id, 2);
        assertEq(l.records(), 2);
        // NOT YET with findings stored exactly
        l.record(address(1), ch, 2, rh, type(uint32).max, 7, "u");
        AcropolusLedger.Record memory r2 = l.latest(address(this), address(1));
        assertEq(r2.critical, type(uint32).max);
        assertEq(r2.high, 7);
    }

    function test_record_reverts() public {
        vm.expectRevert(abi.encodeWithSelector(AcropolusLedger.InvalidVerdict.selector, uint8(0)));
        l.record(target, ch, 0, rh, 0, 0, "");
        vm.expectRevert(abi.encodeWithSelector(AcropolusLedger.InvalidVerdict.selector, uint8(3)));
        l.record(target, ch, 3, rh, 0, 0, "");
        vm.expectRevert(AcropolusLedger.ZeroTarget.selector);
        l.record(address(0), ch, 1, rh, 0, 0, "");
        vm.expectRevert(AcropolusLedger.ZeroHash.selector);
        l.record(target, ch, 1, bytes32(0), 0, 0, "");
        vm.expectRevert(abi.encodeWithSelector(AcropolusLedger.UriTooLong.selector, 257));
        l.record(target, ch, 1, rh, 0, 0, string(new bytes(257)));
        vm.expectRevert(abi.encodeWithSelector(AcropolusLedger.ShipWithBlockingFindings.selector, uint32(1), uint32(0)));
        l.record(target, ch, 1, rh, 1, 0, "");
        vm.expectRevert(abi.encodeWithSelector(AcropolusLedger.ShipWithBlockingFindings.selector, uint32(0), uint32(1)));
        l.record(target, ch, 1, rh, 0, 1, "");
        assertEq(l.records(), 0);
    }

    function test_record_uri_boundary() public {
        l.record(target, ch, 1, rh, 0, 0, string(new bytes(256)));
        assertEq(l.records(), 1);
    }

    function test_anchor_happy_and_events() public {
        vm.warp(5000);
        vm.roll(9);
        bytes32 root = keccak256("root");
        vm.expectEmit(true, true, false, true);
        emit Anchored(1, alice, root, 10, "u");
        vm.prank(alice);
        uint256 id = l.anchor(root, 10, "u");
        assertEq(id, 1);
        assertEq(l.anchors(), 1);
        AcropolusLedger.Anchor memory a = l.latestAnchor(alice);
        assertEq(a.root, root);
        assertEq(a.count, 10);
        assertEq(a.timestamp, 5000);
        assertEq(a.block, 9);
        assertEq(a.id, 1);
        // equal count is allowed
        vm.prank(alice);
        l.anchor(keccak256("r2"), 10, "");
        assertEq(l.latestAnchor(alice).id, 2);
    }

    function test_anchor_reverts() public {
        vm.expectRevert(AcropolusLedger.ZeroHash.selector);
        l.anchor(bytes32(0), 1, "");
        vm.expectRevert(AcropolusLedger.ZeroCount.selector);
        l.anchor(rh, 0, "");
        vm.expectRevert(abi.encodeWithSelector(AcropolusLedger.UriTooLong.selector, 257));
        l.anchor(rh, 1, string(new bytes(257)));
        l.anchor(rh, 5, "");
        vm.expectRevert(abi.encodeWithSelector(AcropolusLedger.CountDecreased.selector, uint64(5), uint64(4)));
        l.anchor(rh, 4, "");
    }

    function test_latest_empty() public view {
        AcropolusLedger.Record memory r = l.latest(alice, target);
        assertEq(r.id, 0);
        assertEq(l.latestAnchor(alice).id, 0);
    }

    function test_attesters_independent() public {
        vm.prank(alice);
        l.record(target, ch, 2, rh, 1, 1, "");
        assertEq(l.latest(bob, target).id, 0);
        vm.prank(bob);
        l.record(target, ch, 1, rh, 0, 0, "");
        assertEq(l.latest(alice, target).verdict, 2);
        assertEq(l.latest(bob, target).verdict, 1);
        vm.prank(alice);
        l.anchor(rh, 50, "");
        vm.prank(bob);
        l.anchor(rh, 1, "");
        assertEq(l.latestAnchor(bob).count, 1);
        assertEq(l.latestAnchor(alice).count, 50);
    }

    // ---- fuzz ----

    function testFuzz_record(uint8 verdict, uint32 c, uint32 h, uint16 uriLen, address t, bytes32 rep) public {
        vm.assume(t != address(0));
        vm.assume(rep != bytes32(0));
        if (!(verdict == 1 || verdict == 2) || uriLen > 256 || (verdict == 1 && (c != 0 || h != 0))) {
            vm.expectRevert();
            l.record(t, ch, verdict, rep, c, h, string(new bytes(uriLen)));
            assertEq(l.records(), 0);
            return;
        }
        assertEq(l.record(t, ch, verdict, rep, c, h, string(new bytes(uriLen))), 1);
        AcropolusLedger.Record memory r = l.latest(address(this), t);
        assertEq(r.verdict, verdict);
        assertEq(r.critical, c);
        assertEq(r.high, h);
        assertEq(r.codehash, ch);
        assertEq(r.reportHash, rep);
    }

    function testFuzz_anchor_monotonic(uint64 a, uint64 b, uint16 uriLen) public {
        a = uint64(bound(a, 1, type(uint64).max));
        l.anchor(rh, a, "");
        bytes memory u = new bytes(uriLen);
        if (b == 0 || b < a || uriLen > 256) {
            vm.expectRevert();
            l.anchor(rh, b, string(u));
            assertEq(l.latestAnchor(address(this)).count, a);
        } else {
            l.anchor(rh, b, string(u));
            assertEq(l.latestAnchor(address(this)).count, b);
        }
    }

    function testFuzz_independence(address x, address y, uint64 cx, uint64 cy) public {
        vm.assume(x != y);
        cx = uint64(bound(cx, 1, type(uint64).max));
        cy = uint64(bound(cy, 1, type(uint64).max));
        vm.prank(x);
        l.anchor(rh, cx, "");
        vm.prank(y);
        l.anchor(rh, cy, "");
        assertEq(l.latestAnchor(x).count, cx);
        assertEq(l.latestAnchor(y).count, cy);
        vm.prank(x);
        l.record(target, ch, 2, rh, 1, 0, "");
        assertEq(l.latest(y, target).id, 0);
    }
}
