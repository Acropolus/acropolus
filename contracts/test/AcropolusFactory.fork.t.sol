// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test, Vm} from "forge-std/Test.sol";
import {AcropolusFactory} from "../src/AcropolusFactory.sol";

interface IForkToken {
    function totalSupply() external view returns (uint256);
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 value) external returns (bool);
}

/// @notice Rehearsal against a real token on an Elysium fork: deploys the factory on the fork (nothing is sent),
///         gives a test user the amount with deal(), runs once and checks that totalSupply fell by exactly the amount.
///         Skipped unless FACTORY_FORK_TOKEN is set. FORK_RPC (default: Kinetiq) and FORK_BLOCK (default: latest).
///         tools/launch-factory.sh runs it against the real $ACROPOLUS before broadcasting.
///         FACTORY_FORK_ALLOW_FALLBACK=1 accepts a dead-address run (burned = false) instead of failing.
contract AcropolusFactoryForkTest is Test {
    function test_fork_run_burns_real_token() public {
        address tokenAddr = vm.envOr("FACTORY_FORK_TOKEN", address(0));
        if (tokenAddr == address(0)) {
            vm.skip(true);
            return;
        }
        string memory rpc = vm.envOr("FORK_RPC", string("https://rpc.elysium.kinetiq.xyz"));
        uint256 blk = vm.envOr("FORK_BLOCK", uint256(0));
        if (blk == 0) vm.createSelectFork(rpc);
        else vm.createSelectFork(rpc, blk);
        assertEq(block.chainid, 99901, "not Elysium");
        require(tokenAddr.code.length > 0, "token has no code at this block");

        IForkToken t = IForkToken(tokenAddr);
        AcropolusFactory f = new AcropolusFactory(tokenAddr);
        uint256 amt = f.amount();
        address user = makeAddr("acropolus-fork-user");
        address dead = f.DEAD();

        deal(tokenAddr, user, amt);
        assertEq(t.balanceOf(user), amt, "deal could not set the balance");
        vm.prank(user);
        t.approve(address(f), amt);

        uint256 supply = t.totalSupply();
        uint256 deadBefore = t.balanceOf(dead);
        vm.recordLogs();
        vm.prank(user);
        uint256 g = gasleft();
        uint256 id = f.run(keccak256("review:0x2d73997d92dacbba952745313c603a2d983eb933"));
        g -= gasleft();
        assertEq(id, 1);
        assertEq(t.balanceOf(user), 0, "user paid exactly the amount");
        assertEq(t.balanceOf(address(f)), 0, "factory keeps nothing");

        Vm.Log[] memory logs = vm.getRecordedLogs();
        bool burned;
        bool seen;
        for (uint256 i; i < logs.length; ++i) {
            if (logs[i].emitter == address(f) && logs[i].topics[0] == AcropolusFactory.Run.selector) {
                (, burned) = abi.decode(logs[i].data, (uint256, bool));
                seen = true;
            }
        }
        assertTrue(seen, "Run logged");

        if (burned) {
            assertEq(supply - t.totalSupply(), amt, "totalSupply fell by exactly the amount");
            emit log_string("REHEARSAL: burn(uint256) works, Run.burned = true");
        } else {
            assertEq(t.balanceOf(dead) - deadBefore, amt, "dead address got exactly the amount");
            emit log_string("REHEARSAL: token has no working burn, Run.burned = false (dead-address fallback)");
            assertTrue(vm.envOr("FACTORY_FORK_ALLOW_FALLBACK", false), "burn(uint256) did not work on this token");
        }
        emit log_named_uint("amount (base units)", amt);
        emit log_named_uint("run() gas, first run, approx", g);
    }
}
