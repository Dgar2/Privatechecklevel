// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;


import {
  FHE,
  ebool,
  euint16,
  euint32,
  euint64,
  externalEuint16,
  externalEuint32,
  externalEuint64
} from "@fhevm/solidity/lib/FHE.sol";

import { ZamaEthereumConfig } from "@fhevm/solidity/config/ZamaConfig.sol";

contract Privatechecklevel is ZamaEthereumConfig {
  /* -------- Ownable -------- */
  address public owner;
  modifier onlyOwner() {
    require(msg.sender == owner, "Not owner");
    _;
  }

  constructor() {
    owner = msg.sender;
  }

  function transferOwnership(address newOwner) external onlyOwner {
    require(newOwner != address(0), "zero owner");
    owner = newOwner;
  }

  /* -------- Reentrancy guard (на будущее для payable-экшенов) -------- */
  uint256 private _locked = 1;
  modifier nonReentrant() {
    require(_locked == 1, "reentrancy");
    _locked = 2;
    _;
    _locked = 1;
  }

  /* -------- Hidden Policy (encrypted) --------
     Правило: eligible, если
       level        >= minLevel
       turnoverWei  >= minTurnoverWei
       countryCode ∈ {country1, country2, country3}  (0 = слот выключен)
  */
  euint32 private eMinLevel;
  euint64 private eMinTurnoverWei;
  euint16 private eCountry1;
  euint16 private eCountry2;
  euint16 private eCountry3;

  event PolicyUpdated();

  /**
   * Owner задаёт зашифрованную политику.
   * Передаются handles, созданные оффчейн через Relayer SDK + proof.
   */
  function setPolicy(
    externalEuint32 _minLevel,
    externalEuint64 _minTurnoverWei,
    externalEuint16 _country1,
    externalEuint16 _country2,
    externalEuint16 _country3,
    bytes calldata   proof
  ) external onlyOwner {
    eMinLevel       = FHE.fromExternal(_minLevel,       proof);
    eMinTurnoverWei = FHE.fromExternal(_minTurnoverWei, proof);
    eCountry1       = FHE.fromExternal(_country1,       proof);
    eCountry2       = FHE.fromExternal(_country2,       proof);
    eCountry3       = FHE.fromExternal(_country3,       proof);

    // Контракт должен иметь доступ к этим ciphertext'ам
    FHE.allowThis(eMinLevel);
    FHE.allowThis(eMinTurnoverWei);
    FHE.allowThis(eCountry1);
    FHE.allowThis(eCountry2);
    FHE.allowThis(eCountry3);

    emit PolicyUpdated();
  }

  /* -------- Applications -------- */

  struct Application {
    // Encrypted inputs
    euint32 eLevel;
    euint64 eTurnoverWei;
    euint16 eCountry;
    // Decision
    ebool   eEligible;   // этот handle делаем публично дешифруемым
    bool    decided;
  }

  mapping(address => Application) private apps;

  event Submitted(address indexed user, bytes32 decisionHandle);

  /**
   * Пользователь отправляет зашифрованные инпуты.
   * Решение вычисляется сразу и делается публично дешифруемым.
   *
   * ВАЖНО: имя функции — submit (не apply), чтобы избежать конфликтов парсера.
   * ABI у фронта остаётся bytes32 для трёх первых аргументов.
   */
  function submit(
    externalEuint32 encLevel,
    externalEuint64 encTurnoverWei,
    externalEuint16 encCountry,
    bytes calldata  proof
  ) external nonReentrant {
    Application storage A = apps[msg.sender];

    // Забираем e-значения из external-хэндлов
    euint32 eL = FHE.fromExternal(encLevel,       proof);
    euint64 eT = FHE.fromExternal(encTurnoverWei, proof);
    euint16 eC = FHE.fromExternal(encCountry,     proof);

    // Разрешим контракту и пользователю доступ (пользователь — для userDecrypt своих инпутов)
    FHE.allowThis(eL); FHE.allow(eL, msg.sender);
    FHE.allowThis(eT); FHE.allow(eT, msg.sender);
    FHE.allowThis(eC); FHE.allow(eC, msg.sender);

    // Валидация по скрытой политике
    ebool okLevel    = FHE.ge(eL, eMinLevel);
    ebool okTurnover = FHE.ge(eT, eMinTurnoverWei);

    ebool isC1 = FHE.eq(eC, eCountry1);
    ebool isC2 = FHE.eq(eC, eCountry2);
    ebool isC3 = FHE.eq(eC, eCountry3);
    ebool okCountry = FHE.or(FHE.or(isC1, isC2), isC3);

    ebool eligible = FHE.and(okLevel, FHE.and(okTurnover, okCountry));

    // Сохраняем и разрешаем дальнейшее использование контрактом
    A.eLevel       = eL;        FHE.allowThis(A.eLevel);
    A.eTurnoverWei = eT;        FHE.allowThis(A.eTurnoverWei);
    A.eCountry     = eC;        FHE.allowThis(A.eCountry);
    A.eEligible    = eligible;  FHE.allowThis(A.eEligible);
    A.decided      = true;

    // Делаем handle решения публично дешифруемым
    FHE.makePubliclyDecryptable(A.eEligible);

    emit Submitted(msg.sender, FHE.toBytes32(A.eEligible));
  }

  /* -------- Minimal getters (только handles) --------
     Никаких FHE-операций в view — просто возвращаем bytes32-хэндлы.
  */

  // Публичный хэндл решения по адресу пользователя
  function getDecisionHandle(address who) external view returns (bytes32) {
    Application storage A = apps[who];
    if (!A.decided) return bytes32(0);
    return FHE.toBytes32(A.eEligible);
    // Этот handle уже публично дешифруемый через Relayer publicDecrypt
  }

  // Мои отправленные инпуты (handles), чтобы фронт мог вызвать userDecrypt
  function getMySubmittedHandles() external view returns (bytes32, bytes32, bytes32) {
    Application storage A = apps[msg.sender];
    return (
      FHE.toBytes32(A.eLevel),
      FHE.toBytes32(A.eTurnoverWei),
      FHE.toBytes32(A.eCountry)
    );
  }
}
