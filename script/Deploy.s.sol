// SPDX-License-Identifier: Apache-2.0
pragma solidity 0.8.24;

import {Script} from "forge-std/Script.sol";
import {console2} from "forge-std/console2.sol";
import {TrialDataset} from "../src/TrialDataset.sol";

/**
 * @title  DeployTrialDataset
 * @notice Deployment script for the Early Storehouse edge-AI robotics trial
 *         provenance registry.
 *
 * @dev Usage (Optimism mainnet):
 *
 *   forge script script/Deploy.s.sol:DeployTrialDataset \
 *     --rpc-url optimism --broadcast --verify
 *
 *   Dry run against a fork (no broadcast):
 *
 *   forge script script/Deploy.s.sol:DeployTrialDataset --rpc-url optimism
 *
 * Environment variables:
 *   PRIVATE_KEY  Deployer key. Local only - never commit it.
 *   OWNER        Address that will own the contract (the Gnosis Safe multisig).
 *                Defaults to the deployer address when unset.
 */
contract DeployTrialDataset is Script {
    function run() external returns (TrialDataset dataset) {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address owner = vm.envOr("OWNER", vm.addr(deployerKey));

        vm.startBroadcast(deployerKey);
        dataset = new TrialDataset(owner);
        vm.stopBroadcast();

        console2.log("TrialDataset deployed:", address(dataset));
        console2.log("Owner (should be the Gnosis Safe):", owner);
    }
}
