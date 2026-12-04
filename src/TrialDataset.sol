// SPDX-License-Identifier: Apache-2.0
pragma solidity 0.8.24;

import {ERC1155} from "@openzeppelin/contracts/token/ERC1155/ERC1155.sol";
import {ERC1155URIStorage} from "@openzeppelin/contracts/token/ERC1155/extensions/ERC1155URIStorage.sol";
import {ERC1155Burnable} from "@openzeppelin/contracts/token/ERC1155/extensions/ERC1155Burnable.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title  TrialDataset
 * @author Early Storehouse
 * @notice On-chain provenance registry for edge-AI robotics agri-food trial data.
 *
 * @dev Each published trial dataset is minted as a unique ERC-1155 token
 *      (id >= 1, supply == 1) whose immutable provenance record - an
 *      Arweave/IPFS content hash plus the experimental parameters - is
 *      written on-chain at the moment of publication. This gives a
 *      tamper-evident timestamp for null results as well as positive ones,
 *      which is the credibility primitive the DeSci funding programmes
 *      (Gitcoin, Ethereum Foundation ESP) expect to see.
 *
 *      The experimental design compares a *control* greenhouse against an
 *      *edge-AI robotics* greenhouse. Each record captures the physical bay,
 *      the treatment (robotic vs control), the intervention under test
 *      (pest-control, irrigation, fertigation, monitoring, data-collection)
 *      and, for robotic work, the unit identifier that performed it.
 *
 *      Tokens are transferable by default, keeping them interoperable with
 *      wallets, marketplaces and DeSci tooling and leaving the door open to
 *      IP-NFT style mechanics later. The owner (intended to be a Gnosis Safe
 *      multisig on Optimism) may additionally flag an individual dataset as
 *      "soulbound" to freeze it as a permanent historical record.
 */
contract TrialDataset is ERC1155URIStorage, ERC1155Burnable, Ownable {
    /// @notice Immutable provenance record attached to a published dataset.
    struct TrialRecord {
        string contentHash; // sha256 / CID of the dataset (e.g. "bafy...", "ar://...")
        string crop; // crop under trial, e.g. "radish"
        string greenhouse; // physical bay identifier, e.g. "A" (robotic) or "B" (control)
        string treatment; // treatment label, e.g. "robotic" or "control"
        string intervention; // action under test, e.g. "irrigation", "pest-control"
        string unitId; // edge-AI robot/unit identifier (empty for control)
        uint64 timestamp; // block timestamp at the moment of publication
    }

    /// @notice Input bundle for {publish}. Grouping the fields keeps the call
    ///         site readable, the ABI stack-friendly and the schema easy to
    ///         extend without breaking the function signature.
    struct TrialInput {
        address researcher; // recipient of the dataset token
        string uri; // metadata URI (typically an `ar://` pointer)
        string contentHash; // sha256 / CID of the dataset
        string crop; // crop under trial
        string greenhouse; // physical bay identifier
        string treatment; // "robotic" or "control"
        string intervention; // action under test
        string unitId; // edge-AI robot/unit identifier (empty for control)
    }

    /// @notice Number of datasets published so far (also the highest token id).
    uint256 public datasetCount;

    /// @dev tokenId => provenance record.
    mapping(uint256 tokenId => TrialRecord) private _records;

    /// @notice tokenId => whether transfers are frozen (soulbound).
    mapping(uint256 tokenId => bool) public soulbound;

    /// @notice Emitted when a new dataset is published and its token minted.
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

    /// @notice Emitted when a dataset is locked into (or released from) soulbound mode.
    event DatasetSoulboundSet(uint256 indexed tokenId, bool locked);

    /// @notice Emitted when the metadata URI of an existing dataset is updated.
    event DatasetURIUpdated(uint256 indexed tokenId, string uri);

    error EmptyContentHash();
    error InvalidResearcher();
    error UnknownDataset(uint256 tokenId);
    error DatasetIsSoulbound(uint256 tokenId);

    /**
     * @param initialOwner Address able to publish datasets and manage the
     *        registry. On Optimism this should be the Gnosis Safe multisig.
     */
    constructor(address initialOwner) ERC1155("") Ownable(initialOwner) {}

    /// @notice Human-readable collection name (read by some marketplaces).
    function name() external pure returns (string memory) {
        return "Early Storehouse Trial Datasets";
    }

    /// @notice Collection symbol (read by some marketplaces).
    function symbol() external pure returns (string memory) {
        return "ESTD";
    }

    /**
     * @dev Resolves the {ERC1155} / {ERC1155URIStorage} `uri` ambiguity caused by
     *      inheriting both extensions, delegating to the storage-backed lookup.
     */
    function uri(uint256 tokenId) public view virtual override(ERC1155, ERC1155URIStorage) returns (string memory) {
        return super.uri(tokenId);
    }

    /**
     * @notice Publish a new trial dataset and mint its certificate of provenance.
     * @dev    Owner-only. Mints exactly one token of a fresh id to
     *         `input.researcher`, writes the provenance record and pins the URI.
     * @param input The dataset parameters and recipient. See {TrialInput}.
     * @return tokenId The newly minted dataset id.
     */
    function publish(TrialInput calldata input) external onlyOwner returns (uint256 tokenId) {
        if (input.researcher == address(0)) revert InvalidResearcher();
        if (bytes(input.contentHash).length == 0) revert EmptyContentHash();

        unchecked {
            tokenId = ++datasetCount; // cannot realistically overflow uint256
        }

        // `block.timestamp` fits comfortably in uint64 for any realistic horizon.
        // forge-lint: disable-next-line(unsafe-typecast)
        uint64 publishedAt = uint64(block.timestamp);

        // Assign field-by-field rather than building the whole struct literal,
        // which keeps each stack frame small and the intent explicit.
        TrialRecord storage rec = _records[tokenId];
        rec.contentHash = input.contentHash;
        rec.crop = input.crop;
        rec.greenhouse = input.greenhouse;
        rec.treatment = input.treatment;
        rec.intervention = input.intervention;
        rec.unitId = input.unitId;
        rec.timestamp = publishedAt;

        _setURI(tokenId, input.uri);

        // Emit before minting: `_mint` performs an external acceptance call on a
        // contract recipient, so emitting afterwards could let a malicious
        // receiver reorder or fabricate logs that off-chain indexers rely on.
        _emitPublished(tokenId, input, publishedAt);

        _mint(input.researcher, tokenId, 1, "");
    }

    /// @dev Emits {DatasetPublished} from a shallow stack frame, keeping the
    ///      six dynamic (string) fields from bloating a single function's stack.
    function _emitPublished(uint256 tokenId, TrialInput calldata input, uint64 publishedAt) private {
        emit DatasetPublished(
            tokenId,
            input.researcher,
            input.contentHash,
            input.crop,
            input.greenhouse,
            input.treatment,
            input.intervention,
            input.unitId,
            publishedAt
        );
    }

    /**
     * @notice Update the metadata URI of an already published dataset.
     * @dev    Owner-only. Useful when an Arweave bundle is re-pinned. The
     *         content hash of the dataset itself is never mutable.
     */
    function setDatasetURI(uint256 tokenId, string calldata uri_) external onlyOwner {
        _requireKnown(tokenId);
        _setURI(tokenId, uri_);
        emit DatasetURIUpdated(tokenId, uri_);
    }

    /**
     * @notice Freeze (or unfreeze) an individual dataset as a permanent record.
     * @dev    Owner-only. While locked the token cannot be transferred, but it
     *         can still be burned. This is the hybrid soulbound toggle.
     */
    function setSoulbound(uint256 tokenId, bool locked) external onlyOwner {
        _requireKnown(tokenId);
        soulbound[tokenId] = locked;
        emit DatasetSoulboundSet(tokenId, locked);
    }

    /// @notice Return the full provenance record for a dataset id.
    function record(uint256 tokenId) external view returns (TrialRecord memory) {
        _requireKnown(tokenId);
        return _records[tokenId];
    }

    /**
     * @dev ERC-1155 transfer hook. Blocks transfers of soulbound datasets while
     *      still permitting minting (from == 0) and burning (to == 0).
     */
    function _update(address from, address to, uint256[] memory ids, uint256[] memory values)
        internal
        virtual
        override
    {
        if (from != address(0) && to != address(0)) {
            uint256 length = ids.length;
            for (uint256 i; i < length; ++i) {
                // Reverting mid-loop is deliberate: a single soulbound id aborts the
                // whole batch transfer, which is the desired all-or-nothing behaviour.
                // forge-lint: disable-next-line(require-revert-in-loop)
                if (soulbound[ids[i]]) revert DatasetIsSoulbound(ids[i]);
            }
        }
        super._update(from, to, ids, values);
    }

    /// @dev Reverts with {UnknownDataset} when `tokenId` has never been published.
    function _requireKnown(uint256 tokenId) private view {
        if (tokenId == 0 || tokenId > datasetCount) revert UnknownDataset(tokenId);
    }
}
