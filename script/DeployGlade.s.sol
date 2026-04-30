// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {Glade} from "../src/Glade.sol";

/// @notice Deploys the Glade implementation contract via CREATE2 for a
/// deterministic, chain-agnostic address.
///
/// One deployment serves any number of EOAs — each EOA points its 7702
/// delegation at the address logged by this script. Using CREATE2 with a
/// fixed semver salt means redeploying on a new chain produces the same
/// address, so users can sign one 7702 authorization that works everywhere.
///
/// The salt encodes the implementation version. Bumping the version (e.g.,
/// to "glade.v0.0.2") yields a new address — intentional, since a new impl
/// requires a new authorization anyway.
///
/// Usage (Base mainnet):
///   forge script script/DeployGlade.s.sol:DeployGlade \
///       --rpc-url base --broadcast --verify
///
/// Usage (Base Sepolia):
///   forge script script/DeployGlade.s.sol:DeployGlade \
///       --rpc-url base_sepolia --broadcast --verify
contract DeployGlade is Script {
    bytes32 internal constant SALT = keccak256("glade.v0.0.1");

    function run() external returns (Glade glade) {
        bytes32 initCodeHash = keccak256(type(Glade).creationCode);
        address predicted = vm.computeCreate2Address(SALT, initCodeHash);

        console2.log("Chain id:       ", block.chainid);
        console2.log("Salt:           ", vm.toString(SALT));
        console2.log("InitCode hash:  ", vm.toString(initCodeHash));
        console2.log("Predicted addr: ", predicted);

        if (predicted.code.length > 0) {
            console2.log("Already deployed at predicted address; nothing to do.");
            return Glade(payable(predicted));
        }

        vm.startBroadcast();
        glade = new Glade{salt: SALT}();
        vm.stopBroadcast();

        require(address(glade) == predicted, "DeployGlade: address mismatch");
        console2.log("Deployed:       ", address(glade));
    }
}
