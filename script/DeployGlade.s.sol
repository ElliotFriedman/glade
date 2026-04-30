// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {Glade} from "../src/Glade.sol";

/// @notice Deploys the Glade implementation contract.
///
/// One deployment serves any number of EOAs — each EOA points its 7702
/// delegation at the address logged by this script. The contract has no
/// constructor arguments; per-EOA state (`delay`, `queuedActions`) is
/// initialized via the EOA's first self-call to `setDelay(N)`.
///
/// Usage (Base mainnet):
///   forge script script/DeployGlade.s.sol:DeployGlade \
///       --rpc-url base --broadcast --verify
///
/// Usage (Base Sepolia):
///   forge script script/DeployGlade.s.sol:DeployGlade \
///       --rpc-url base_sepolia --broadcast --verify
contract DeployGlade is Script {
    function run() external returns (Glade glade) {
        vm.startBroadcast();
        glade = new Glade();
        vm.stopBroadcast();

        console2.log("Glade deployed at:", address(glade));
        console2.log("Chain id:", block.chainid);
    }
}
