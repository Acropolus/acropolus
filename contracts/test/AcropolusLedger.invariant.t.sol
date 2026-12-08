// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {AcropolusLedger} from "../src/AcropolusLedger.sol";

contract Handler is Test {
    AcropolusLedger public l;
    uint256 public okRecords;
    uint256 public okAnchors;
    address[3] public actors = [address(0xA1), address(0xA2), address(0xA3)];
    mapping(address => uint64) public maxCount;

    constructor(AcropolusLedger _l) {
        l = _l;
    }

    function rec(uint8 actor, address t, uint8 verdict, uint32 c, uint32 h, uint16 uriLen) external {
        address a = actors[actor % 3];
        vm.prank(a);
        try l.record(t, bytes32(uint256(1)), verdict, bytes32(uint256(2)), c, h, string(new bytes(uriLen))) {
            okRecords++;
        } catch {}
    }

    function anc(uint8 actor, uint64 count, bytes32 root, uint16 uriLen) external {
        address a = actors[actor % 3];
        vm.prank(a);
        try l.anchor(root, count, string(new bytes(uriLen))) {
            okAnchors++;
            maxCount[a] = count;
        } catch {}
    }

    function anchoredCount(address a) external view returns (uint64) {
        return l.latestAnchor(a).count;
    }
}

contract AcropolusLedgerInvariantTest is Test {
    AcropolusLedger l;
    Handler h;
    uint64[3] last;

    function setUp() public {
        l = new AcropolusLedger();
        h = new Handler(l);
        targetContract(address(h));
        bytes4[] memory sel = new bytes4[](2);
        sel[0] = Handler.rec.selector;
        sel[1] = Handler.anc.selector;
        targetSelector(FuzzSelector({addr: address(h), selectors: sel}));
    }

    function invariant_recordsEqualsSuccesses() public view {
        assertEq(l.records(), h.okRecords());
        assertEq(l.anchors(), h.okAnchors());
    }

    function invariant_anchorCountNeverDecreases() public {
        for (uint256 i = 0; i < 3; i++) {
            uint64 c = h.anchoredCount(h.actors(i));
            assertGe(c, last[i]);
            last[i] = c;
        }
    }
}
