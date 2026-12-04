// SPDX-License-Identifier: Apache-2.0
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {TrialDataset} from "../src/TrialDataset.sol";

contract TrialDatasetTest is Test {
    TrialDataset internal dataset;

    address internal owner;
    address internal researcher;
    address internal recipient;

    string internal constant ARWEAVE_URI = "ar://bundle-txid/metadata.json";
    string internal constant CONTENT_HASH = "sha256:0abc123def456";
    string internal constant CROP = "radish";
    string internal constant GREENHOUSE = "A";
    string internal constant TREATMENT = "robotic";
    string internal constant INTERVENTION = "irrigation";
    string internal constant UNIT_ID = "es-amr-01";

    event DatasetPublished(
        uint256 indexed tokenId,
        address indexed researcher,
        string contentHash,
        string crop,
        string greenhouse,
        string treatment,
        string intervention,
        string unitId,
        uint64 timestamp
    );
    event DatasetSoulboundSet(uint256 indexed tokenId, bool locked);
    event DatasetURIUpdated(uint256 indexed tokenId, string uri);

    function setUp() public {
        owner = makeAddr("owner");
        researcher = makeAddr("researcher");
        recipient = makeAddr("recipient");

        vm.warp(1_700_000_000);
        vm.prank(owner);
        dataset = new TrialDataset(owner);
    }

    /// @dev Default robotic-arm dataset parameters.
    function _defaultInput() internal view returns (TrialDataset.TrialInput memory in_) {
        in_.researcher = researcher;
        in_.uri = ARWEAVE_URI;
        in_.contentHash = CONTENT_HASH;
        in_.crop = CROP;
        in_.greenhouse = GREENHOUSE;
        in_.treatment = TREATMENT;
        in_.intervention = INTERVENTION;
        in_.unitId = UNIT_ID;
    }

    /// @dev Publish one default (robotic-arm) dataset as the owner and return its id.
    function _publish() internal returns (uint256) {
        TrialDataset.TrialInput memory in_ = _defaultInput();
        vm.prank(owner);
        return dataset.publish(in_);
    }

    // -------------------------------------------------------------------
    // publish
    // -------------------------------------------------------------------

    function test_publish_mintsSingleTokenToResearcher() public {
        uint256 tokenId = _publish();

        assertEq(tokenId, 1);
        assertEq(dataset.balanceOf(researcher, tokenId), 1);
        assertEq(dataset.datasetCount(), 1);
    }

    function test_publish_storesProvenanceRecord() public {
        uint256 tokenId = _publish();
        TrialDataset.TrialRecord memory rec = dataset.record(tokenId);

        assertEq(rec.contentHash, CONTENT_HASH);
        assertEq(rec.crop, CROP);
        assertEq(rec.greenhouse, GREENHOUSE);
        assertEq(rec.treatment, TREATMENT);
        assertEq(rec.intervention, INTERVENTION);
        assertEq(rec.unitId, UNIT_ID);
        assertEq(rec.timestamp, uint64(block.timestamp));
    }

    function test_publish_setsTokenURI() public {
        uint256 tokenId = _publish();
        assertEq(dataset.uri(tokenId), ARWEAVE_URI);
    }

    function test_publish_emitsEvent() public {
        vm.expectEmit(true, true, false, true);
        emit DatasetPublished(
            1, researcher, CONTENT_HASH, CROP, GREENHOUSE, TREATMENT, INTERVENTION, UNIT_ID, uint64(block.timestamp)
        );
        _publish();
    }

    function test_publish_allowsEmptyUnitIdForControl() public {
        TrialDataset.TrialInput memory in_ = _defaultInput();
        in_.contentHash = "sha256:control";
        in_.greenhouse = "B";
        in_.treatment = "control";
        in_.intervention = "monitoring";
        in_.unitId = "";

        vm.prank(owner);
        uint256 tokenId = dataset.publish(in_);

        TrialDataset.TrialRecord memory rec = dataset.record(tokenId);
        assertEq(rec.treatment, "control");
        assertEq(rec.unitId, "");
    }

    function test_publish_incrementsIdsForSuccessiveDatasets() public {
        uint256 first = _publish();

        TrialDataset.TrialInput memory in_ = _defaultInput();
        in_.contentHash = "sha256:second";
        in_.crop = "carrot";
        in_.greenhouse = "B";
        in_.treatment = "control";
        in_.unitId = "";

        vm.prank(owner);
        uint256 second = dataset.publish(in_);

        assertEq(first, 1);
        assertEq(second, 2);
        assertEq(dataset.datasetCount(), 2);
    }

    function test_publish_revertsForNonOwner() public {
        TrialDataset.TrialInput memory in_ = _defaultInput();
        vm.prank(researcher);
        vm.expectRevert();
        dataset.publish(in_);
    }

    function test_publish_revertsForZeroResearcher() public {
        TrialDataset.TrialInput memory in_ = _defaultInput();
        in_.researcher = address(0);
        vm.prank(owner);
        vm.expectRevert(TrialDataset.InvalidResearcher.selector);
        dataset.publish(in_);
    }

    function test_publish_revertsForEmptyContentHash() public {
        TrialDataset.TrialInput memory in_ = _defaultInput();
        in_.contentHash = "";
        vm.prank(owner);
        vm.expectRevert(TrialDataset.EmptyContentHash.selector);
        dataset.publish(in_);
    }

    // -------------------------------------------------------------------
    // transferability & soulbound toggle
    // -------------------------------------------------------------------

    function test_tokensAreTransferableByDefault() public {
        uint256 tokenId = _publish();

        vm.prank(researcher);
        dataset.safeTransferFrom(researcher, recipient, tokenId, 1, "");

        assertEq(dataset.balanceOf(recipient, tokenId), 1);
        assertEq(dataset.balanceOf(researcher, tokenId), 0);
    }

    function test_record_survivesTransfer() public {
        uint256 tokenId = _publish();

        vm.prank(researcher);
        dataset.safeTransferFrom(researcher, recipient, tokenId, 1, "");

        // Provenance lives in a mapping, so it is unaffected by token movement.
        TrialDataset.TrialRecord memory rec = dataset.record(tokenId);
        assertEq(rec.contentHash, CONTENT_HASH);
        assertEq(rec.unitId, UNIT_ID);
    }

    function test_setSoulbound_blocksTransfer() public {
        uint256 tokenId = _publish();

        vm.prank(owner);
        dataset.setSoulbound(tokenId, true);

        vm.prank(researcher);
        vm.expectRevert(abi.encodeWithSelector(TrialDataset.DatasetIsSoulbound.selector, tokenId));
        dataset.safeTransferFrom(researcher, recipient, tokenId, 1, "");
    }

    function test_setSoulbound_emitsEvent() public {
        uint256 tokenId = _publish();

        vm.expectEmit(true, false, false, true);
        emit DatasetSoulboundSet(tokenId, true);

        vm.prank(owner);
        dataset.setSoulbound(tokenId, true);
    }

    function test_setSoulbound_isReversible() public {
        uint256 tokenId = _publish();

        vm.startPrank(owner);
        dataset.setSoulbound(tokenId, true);
        dataset.setSoulbound(tokenId, false);
        vm.stopPrank();

        vm.prank(researcher);
        dataset.safeTransferFrom(researcher, recipient, tokenId, 1, "");
        assertEq(dataset.balanceOf(recipient, tokenId), 1);
    }

    function test_setSoulbound_stillAllowsBurn() public {
        uint256 tokenId = _publish();

        vm.prank(owner);
        dataset.setSoulbound(tokenId, true);

        vm.prank(researcher); // the token holder burns their own dataset
        dataset.burn(researcher, tokenId, 1);

        assertEq(dataset.balanceOf(researcher, tokenId), 0);
    }

    function test_setSoulbound_onlyOwner() public {
        uint256 tokenId = _publish();

        vm.prank(researcher);
        vm.expectRevert();
        dataset.setSoulbound(tokenId, true);
    }

    function test_setSoulbound_revertsForUnknownDataset() public {
        vm.prank(owner);
        vm.expectRevert(abi.encodeWithSelector(TrialDataset.UnknownDataset.selector, 42));
        dataset.setSoulbound(42, true);
    }

    // -------------------------------------------------------------------
    // metadata URI
    // -------------------------------------------------------------------

    function test_setDatasetURI_updatesUri() public {
        uint256 tokenId = _publish();

        vm.expectEmit(true, false, false, true);
        emit DatasetURIUpdated(tokenId, "ar://new-bundle/metadata.json");

        vm.prank(owner);
        dataset.setDatasetURI(tokenId, "ar://new-bundle/metadata.json");

        assertEq(dataset.uri(tokenId), "ar://new-bundle/metadata.json");
    }

    function test_setDatasetURI_onlyOwner() public {
        uint256 tokenId = _publish();

        vm.prank(researcher);
        vm.expectRevert();
        dataset.setDatasetURI(tokenId, "ar://nope");
    }

    // -------------------------------------------------------------------
    // records & introspection
    // -------------------------------------------------------------------

    function test_record_revertsForUnknownDataset() public {
        vm.expectRevert(abi.encodeWithSelector(TrialDataset.UnknownDataset.selector, 99));
        dataset.record(99);
    }

    function test_metadata_nameAndSymbol() public view {
        assertEq(dataset.name(), "Early Storehouse Trial Datasets");
        assertEq(dataset.symbol(), "ESTD");
    }

    function test_supportsInterface() public view {
        assertTrue(dataset.supportsInterface(0xd9b67a26)); // ERC-1155
        assertTrue(dataset.supportsInterface(0x0e89341c)); // ERC-1155MetadataURI
    }

    function test_ownerIsSet() public view {
        assertEq(dataset.owner(), owner);
    }
}
