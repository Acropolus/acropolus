// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script, console} from "forge-std/Script.sol";
import {AcropolusLedger} from "../src/AcropolusLedger.sol";

/// @notice Deploys AcropolusLedger. No constructor arguments.
contract Deploy is Script {
    function run() external returns (AcropolusLedger ledger) {
        vm.startBroadcast();
        ledger = new AcropolusLedger();
        vm.stopBroadcast();
        console.log("AcropolusLedger:", address(ledger));
    }
}
