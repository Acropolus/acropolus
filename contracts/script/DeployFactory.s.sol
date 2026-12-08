// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script, console} from "forge-std/Script.sol";
import {AcropolusFactory} from "../src/AcropolusFactory.sol";

/// @notice Deploys AcropolusFactory for the token in env TOKEN_CA ($ACROPOLUS on Elysium).
contract DeployFactory is Script {
    function run() external returns (AcropolusFactory factory) {
        address token = vm.envAddress("TOKEN_CA");
        require(token.code.length > 0, "TOKEN_CA has no code on this chain");
        vm.startBroadcast();
        factory = new AcropolusFactory(token);
        vm.stopBroadcast();
        console.log("AcropolusFactory:", address(factory));
        console.log("token:", factory.token());
        console.log("amount (base units):", factory.amount());
    }
}
