# Early Storehouse — Trial Datasets

On-chain provenance for edge-AI robotics agri-food trial data.

This repository holds the Phase 0 "build proof" infrastructure for Early
Storehouse: an ERC-1155 smart contract that timestamps each published trial
dataset on-chain. Each dataset is minted as a unique token (`id >= 1`,
`supply == 1`) together with an immutable record of its content hash and
experimental parameters — a tamper-evident trail for null results as well as
positive ones.

The trial design compares a **control** greenhouse against an **edge-AI
robotics** greenhouse. Every record captures the physical bay, the treatment
(`robotic` vs `control`), the intervention under test (`pest-control`,
`irrigation`, `fertigation`, `monitoring`, `data-collection`) and, for robotic
work, the unit identifier that performed it.

Target chain: **Optimism** (L2) · Owner: a **Gnosis Safe** multisig.

> **Status:** contract rewritten for the edge-AI robotics programme. `forge
> build --sizes`, `forge fmt --check` and `forge test` are green locally —
> solc 0.8.24, `cancun`, IR pipeline (`via_ir = true`), no lint warnings,
> **23/23 tests passing**. Runtime bytecode is **8,684 B** against the
> 24,576 B EIP-170 limit. Not yet deployed.

## Contract

`src/TrialDataset.sol` — an ERC-1155 registry built on OpenZeppelin v5
(`ERC1155URIStorage`, `ERC1155Burnable`, `Ownable`). Collection name
**"Early Storehouse Trial Datasets"**, symbol **ESTD**.

`publish` takes a single `TrialInput` struct (six dynamic `string` fields would
otherwise overflow the compiler stack):

| Function | Access | Purpose |
| --- | --- | --- |
| `publish(TrialInput input)` | owner | Mint one token for a new dataset, write its provenance record and pin its URI; returns the `tokenId`. |
| `record(tokenId)` | anyone | Read the stored `TrialRecord` (see schema below). |
| `setDatasetURI(tokenId, uri)` | owner | Re-pin the metadata URI (e.g. after re-uploading to Arweave). Content hash is immutable. |
| `setSoulbound(tokenId, locked)` | owner | Freeze an individual dataset so it can no longer be transferred. |
| `datasetCount()` | anyone | Number of datasets published so far (also the latest token id). |
| `uri(tokenId)` | anyone | ERC-1155 metadata URI (typically an `ar://` Arweave pointer). |

### Record schema (`TrialRecord`)

| Field | Meaning |
| --- | --- |
| `contentHash` | sha256 / CID of the dataset payload |
| `crop` | crop under trial, e.g. `radish` |
| `greenhouse` | physical bay id, e.g. `A` (robotic) / `B` (control) |
| `treatment` | `robotic` or `control` |
| `intervention` | `pest-control` · `irrigation` · `fertigation` · `monitoring` · `data-collection` |
| `unitId` | edge-AI robot / unit identifier (empty for control) |
| `timestamp` | block timestamp at publication |

### Token model — transferable, with a soulbound toggle

Tokens are **transferable by default**, which keeps them interoperable with
wallets, marketplaces and DeSci tooling, and leaves room for IP-NFT style
mechanics later. Because the provenance record lives in a contract mapping,
it is **immutable regardless of whether a token moves** — so locking
transfers is never required to preserve the proof.

When a dataset should be a permanent historical artefact, the owner can flip
`setSoulbound(id, true)` to freeze that single token. Locked tokens can still
be burned. This "hybrid" approach avoids the dead-end of a fully soulbound
contract while keeping the option to enshrine individual records.

## Repository layout

```
.
├── foundry.toml                 # solc 0.8.24, Optimism RPC + etherscan, via_ir
├── remappings.txt               # OpenZeppelin + forge-std import paths
├── src/
│   └── TrialDataset.sol         # the registry contract
├── script/
│   └── Deploy.s.sol             # deployment script (sets owner = Gnosis Safe)
├── test/
│   └── TrialDataset.t.sol
├── .github/workflows/test.yml   # CI: forge fmt --check, build, test
├── .gitattributes               # LF normalisation across platforms
├── .env.example                 # copy to .env and fill in
└── README.md
```

## Prerequisites

Install [Foundry](https://book.getfoundry.sh/getting-started/installation):

```bash
curl -L https://foundry.paradigm.xyz | bash
foundryup
```

> On older distros whose glibc predates Foundry's Linux builds (e.g. Ubuntu
> 20.04), use the statically-linked **Alpine** release from the
> [Foundry releases page](https://github.com/foundry-rs/foundry/releases)
> (`foundry_v*_alpine_amd64.tar.gz`).

## Setup

Dependencies are **git submodules**, so clone recursively:

```bash
git clone --recursive https://github.com/Early-storehouse/early-storehouse-phytoacoustics.git
cd early-storehouse-phytoacoustics

# Already cloned without --recursive? Fetch the dependencies with:
git submodule update --init --recursive
```

Pinned dependencies:

| Dependency | Version | Path |
| --- | --- | --- |
| [OpenZeppelin Contracts](https://github.com/OpenZeppelin/openzeppelin-contracts) | `v5.1.0` | `lib/openzeppelin-contracts` |
| [forge-std](https://github.com/foundry-rs/forge-std) | `v1.9.4` | `lib/forge-std` |

## Build & test

Foundry reference: [Building and testing](https://book.getfoundry.sh/forge/building-and-testing).

```bash
forge build --sizes
forge test -vvv
```

`foundry.toml` enables the IR pipeline (`via_ir = true`) because `publish`
carries six dynamic `string` fields; the legacy codegen stack overflows on
them. Expect `23 tests passed, 0 failed` and a runtime size of **8,684 B**
(24,576 B EIP-170 limit). CI (`.github/workflows/test.yml`) runs
`forge fmt --check`, `forge build --sizes` and `forge test` on every push to
`main`/`dev0`/`edge-ai-robotics` and on every pull request.

## Deploy to Optimism

```bash
cp .env.example .env        # then fill in PRIVATE_KEY and OWNER (Gnosis Safe)

# Dry run (no broadcast):
forge script script/Deploy.s.sol:DeployTrialDataset --rpc-url optimism

# Broadcast + verify:
forge script script/Deploy.s.sol:DeployTrialDataset \
  --rpc-url optimism --broadcast --verify
```

The contract owner is set to the `OWNER` address at construction. Deploy with
`OWNER` pointed at the Early Storehouse Gnosis Safe so that publishing is a
multisig action from day one. To rehearse cheaply, use `--rpc-url
optimism_sepolia` first.

## Publishing your first dataset

```bash
# 1. Upload the dataset + metadata JSON to Arweave and note the URI
#    (e.g. ar://<tx-id>) and the content hash.

# 2. Publish via cast, as the owner / Gnosis Safe. `publish` takes one
#    TrialInput tuple: (researcher, uri, contentHash, crop, greenhouse,
#    treatment, intervention, unitId).
cast send $DATASET_ADDRESS \
  "publish((address,string,string,string,string,string,string,string))" \
  "($RESEARCHER,\"ar://<tx-id>\",\"<content-hash>\",\"radish\",\"A\",\"robotic\",\"irrigation\",\"es-amr-01\")" \
  --rpc-url optimism --private-key $PRIVATE_KEY
```

## Design notes

- **Provenance lives in a mapping**, not derived from token ownership, so it
  survives transfers and burns.
- **One token per dataset** (`supply == 1`) keeps "who holds this record"
  unambiguous.
- **Owner = Gnosis Safe**, so the publish / administrative keys are never a
  single hot wallet.
- **Arweave for payload, Optimism for proof** — the chain only stores the
  content hash and parameters, keeping gas costs trivial.
- **`TrialInput` struct + via-IR** keep the six-string ABI both ergonomic and
  compilable without stack-too-deep workarounds in the call sites.

## License

Apache-2.0 — see [LICENSE](./LICENSE).

