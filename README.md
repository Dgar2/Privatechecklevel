# Private check level • FHEVM (Zama)

> **Private inputs → hidden policy → public decision**
> Users submit encrypted attributes; the contract evaluates a private policy fully on-chain using Zama FHEVM. Only the final decision (eligible / not eligible) becomes publicly decryptable. Inputs remain private and are decryptable only by the user via **userDecrypt**.

---

## 1) What is this project?

**Private check level** is a minimal, production‑oriented reference dApp that demonstrates:

* End‑to‑end private user inputs with Zama FHEVM
* Encrypted, on-chain business policy (“eligibility rules”)
* Publicly decryptable decision handle, while inputs are private to the submitter
* A clean single‑page frontend with both **User** and **Admin** sections

**Why?** Many integrations need to gate premium/partner tariffs without revealing scoring, thresholds, or country allowlists. This repo shows how to do that without sacrificing UX.

---

## 2) How the decision model works

The contract stores the **policy** in encrypted form:

* `minLevel` (euint32)
* `minTurnoverWei` (euint64)
* `country1, country2, country3` (euint16 each; `0` = disabled slot)

A user applies with encrypted inputs:

* `level` (euint32)
* `turnoverWei` (euint64; turnover in wei)
* `countryCode` (euint16)

The contract computes, inside FHE, the boolean:

```
eligible := (level >= minLevel)
        AND (turnoverWei >= minTurnoverWei)
        AND (countryCode ∈ {country1, country2, country3})
```

* The **decision** (an `ebool`) is **made publicly decryptable** via `FHE.makePubliclyDecryptable`.
* The **user’s inputs** are **not** publicly decryptable; they are only decryptable by the user using **EIP‑712 userDecrypt** through the Relayer.

> **Note on “winnings”**: In similar Zama hackathon winners, projects describe “win/loss” models. Here, the “win” is **eligibility**. You can plug a reward or tariff activation step after a positive decision.

---

## 3) Live parameters

* **Network**: Sepolia (11155111)
* **Contract (deployed)**: `0x96A693E217eEC77f8382f61857BCEc25ce5049f2`
* **Relayer**: `https://relayer.testnet.zama.org`
* **Gateway**: `https://gateway.testnet.zama.org`

> Update these in `frontend/public/index.html` if you redeploy.

---

## 4) Frontend: interface & usage

The app is a single page (`index.html`) with two roles:

### 4.1 User section — Apply & check decision

* **Inputs**: Level (integer), Turnover (ETH), Country code (integer)
* **Action**: “Check eligibility”

  * The browser uses the Relayer SDK to create an encrypted input buffer and generate the ZK/FHE input proof.
  * It calls `applyForTariff(encLevel, encTurnoverWei, encCountry, proof)`.
* **Decision panel**:

  * **Public decision** — reads the handle from `getMyHandles()` and calls `publicDecrypt` to obtain `Eligible/Not eligible`.
  * **Your submitted (private)** — calls `getMyHandles()`, then performs **userDecrypt** (EIP‑712) for the user’s own level/turnover/country values.

### 4.2 Admin section — Set Policy (encrypted)

* **Fields**: Min Level, Min Turnover (ETH), Country1, Country2, Country3
* **Action**: “Set Policy”

  * Uses Relayer SDK to encrypt the policy values and produce a proof.
  * Calls `setPolicy(encMinLevel, encMinTurnoverWei, encCountry1, encCountry2, encCountry3, proof)`.
  * Internally the contract stores ciphertexts and calls `FHE.allowThis` and leaves the values non‑public.

### 4.3 Log panel

* Shows step‑by‑step actions (connect, encrypt, tx hash, decrypt results, errors).

---

## 5) Project structure

```
.
├─ contracts/
│  └─ Privatechecklevel.sol     # The FHEVM contract (Zama libs)
├─ deploy/
│  └─ 00_deploy.js             # (optional) your hardhat-deploy script
├─ frontend/
│  └─ public/
│     └─ index.html            # Single-page app (User + Admin)
├─ server.js                   # Express static server with COOP/COEP headers
├─ hardhat.config.ts|js        # Hardhat config
├─ package.json
└─ README.md                   # This file
```

---

## 6) Run locally

**Requirements**: Node 18+, MetaMask, some Sepolia ETH for gas.

### 6.1 Install & compile

```bash
npm i
npx hardhat clean
npx hardhat compile
```

### 6.2 Deploy to Sepolia

```bash
npx hardhat deploy --network sepolia
# or
npx hardhat run scripts/deploy.ts --network sepolia
```

Note the deployed address and update `CONTRACT_ADDRESS` in `frontend/public/index.html` if different.

### 6.3 Start the local server

```bash
node server.js
# Opens at http://localhost:3022
```

The server sets **COOP/COEP** headers required for WASM/Workers used by the Relayer SDK.

---

## 7) Smart contract (high level)

Key points adopted from winning Zama examples and adapted here:

* **Encrypted State**: policy values are stored as `euint*/ebool` and are never made public.
* **Public Decision Only**: `FHE.makePubliclyDecryptable(eEligible)` exposes just the final boolean.
* **Private Inputs**: Inputs are authorized to the user with `FHE.allow(eX, msg.sender)` so they can decrypt their own submissions via **userDecrypt**.
* **No FHE in `view`**: All homomorphic ops happen during state‑changing calls.
* **Handles‑only Getters**: `getMyHandles()` returns ciphertext handles (`bytes32`) for Relayer operations; no cleartext ever leaves the chain.

### 7.1 Exposed selectors

* `setPolicy(externalEuint32, externalEuint64, externalEuint16, externalEuint16, externalEuint16, bytes)` — **owner only**
* `applyForTariff(externalEuint32, externalEuint64, externalEuint16, bytes)` — user application
* `getMyHandles() → (bytes32 levelH, bytes32 turnoverH, bytes32 countryH, bytes32 decisionH, bool decided)`
* `owner()` / `transferOwnership(address)`

---

## 8) Cryptographic flows

### 8.1 Public decrypt (decision)

* UI calls `getMyHandles()` → `decisionH`
* Relayer `publicDecrypt([{handle: decisionH, contractAddress: CONTRACT}])` → `0/1`

### 8.2 Private decrypt (user’s own inputs)

* UI requests EIP‑712 signature (`UserDecryptRequestVerification`) for the user.
* Relayer `userDecrypt([{handle: levelH/countryH/turnoverH, contractAddress: CONTRACT}], userKeyPair, signature, …)`
* Only the signer can decrypt their values. No other party learns the inputs.

---

## 9) Design choices borrowed from Zama winners

Inspired by the linked winners, we included:

* **Clear “How it works” diagrams** (in prose here) and a concise end‑to‑end flow, as seen in *FHEGuessr* and *PayProof*.
* **Explicit Privacy Guarantees** and **Threat Model** language from *OBOL* and *Ratings*.
* **Developer‑friendly Runbook** (install → deploy → run) like *Zolymarket*.
* **Simple UX with Logs** and status chips, akin to *fhedback*.
* **Handle‑centric API** for decrypt flows, making frontend code straightforward to read and extend.

> If you’d like, we can add a PNG diagram and screenshots similar to those repos.

---

## 10) Security & privacy guarantees

* Policy parameters are encrypted on-chain and never published in clear.
* Only the decision bit is public; it leaks minimal information.
* Users can privately decrypt only their own inputs via EIP‑712 authorization.
* Contract uses a simple non‑reentrancy guard for future payable extensions.

**Considerations**

* Side‑channel risks (gas usage, timing) are minimized by keeping homomorphic ops constant‑shape, but real deployments should audit for edge‑case leakage.
* Admin key management matters: anyone with `owner` can replace the policy.

---

## 11) Extend the project

* **Tariff activation**: After `eligible == true`, mint an access NFT or set an on-chain flag the partner backend validates.
* **Revocation / rotation**: Add epoching to policy values, allow rotating country sets, and keep historical decisions per user.
* **Auditable proofs**: Persist decision timestamps, add an allowlist of relayers, or integrate rate limiting.

---

## 12) Troubleshooting

* **Relayer SDK load issues**: Ensure COOP/COEP headers are set (our `server.js` does this). Try another CDN mirror defined in `index.html`.
* **Chain mismatch**: The UI enforces Sepolia (11155111). Switch network in MetaMask if prompted.
* **Decrypt shape mismatches**: We normalize `publicDecrypt` responses in the UI to handle SDK variations.

---

## 13) License

MIT.
