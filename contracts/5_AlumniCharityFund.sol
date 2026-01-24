// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

contract AlumniCharityFund {
    address public admin;
    
    // Константы и лимиты
    uint256 public constant FIXED_PAYMENT = 0.1 ether;
    uint256 public constant MAX_BENEFICIARIES = 50;
    uint256 public constant MAX_PARTICIPANTS = 200;
    uint256 public constant VOTING_THRESHOLD_PERCENT = 51;
    uint256 public constant VOTING_DURATION = 7 days;
    uint256 public constant MIN_DEPOSIT = 0.01 ether;
    uint256 public constant MAX_INDIVIDUAL_BALANCE = 500 ether;
    
    // Структуры
    struct Beneficiary {
        string name;
        address wallet;
        bool isActive;
        uint256 addedTimestamp;
    }
    
    struct Participant {
        uint256 balance;
        bool isActive;
        uint256 joinedTimestamp;
    }
    
    struct Proposal {
        uint256 proposalId;
        ProposalType proposalType;
        string beneficiaryName;
        address beneficiaryAddress;
        uint256 votesFor;
        uint256 votesAgainst;
        uint256 totalVoters;
        uint256 creationTime;
        bool executed;
        address proposer;
        mapping(address => bool) hasVoted;
    }
    
    enum ProposalType { ADD_BENEFICIARY, REMOVE_BENEFICIARY }
    
    // Хранилища
    mapping(address => Participant) public participants;
    Beneficiary[] public beneficiaries;
    uint256 public totalFunds;
    uint256 public lastPayoutDate;
    
    // Система предложений
    uint256 public proposalCount;
    mapping(uint256 => Proposal) public proposals;
    
    // Хранилище для целей депозита (опционально)
    mapping(address => mapping(string => uint256)) public depositPurposes;
    
    // События
    event ParticipantJoined(address indexed participant, uint256 amount);
    event FundsDeposited(address indexed participant, uint256 amount, uint256 newBalance);
    event BeneficiaryProposed(
        uint256 indexed proposalId,
        ProposalType proposalType,
        string name,
        address beneficiaryAddress,
        address proposer
    );
    event Voted(uint256 indexed proposalId, address indexed voter, bool support);
    event BeneficiaryAdded(string name, address beneficiaryAddress);
    event BeneficiaryRemoved(string name, address beneficiaryAddress);
    event PayoutExecuted(uint256 amountPerBeneficiary, uint256 totalDistributed);
    event FundsWithdrawn(address indexed participant, uint256 amount);
    event ReferralBonus(address indexed referrer, address indexed newParticipant, uint256 bonusAmount);
    event NonParticipantDepositAttempt(address indexed sender, uint256 amount);
    
    // Модификаторы
    modifier onlyAdmin() {
        require(msg.sender == admin, "Only admin can call this");
        _;
    }
    
    modifier onlyParticipant() {
        require(participants[msg.sender].isActive, "Only active participants can call this");
        _;
    }
    
    constructor() {
        admin = msg.sender;
        lastPayoutDate = block.timestamp;
    }
    
    // Внутренние функции
    
    // Обработка депозита
    function _processDeposit(address participant, uint256 amount) internal {
        require(amount >= MIN_DEPOSIT, "Deposit too small");
        require(
            participants[participant].balance + amount <= MAX_INDIVIDUAL_BALANCE,
            "Exceeds maximum individual balance"
        );
        
        uint256 oldBalance = participants[participant].balance;
        participants[participant].balance += amount;
        totalFunds += amount;
        
        // Проверка на переполнение
        assert(participants[participant].balance >= oldBalance);
    }
    
    // Автоматическая регистрация
    function _autoJoinFund(address newParticipant, uint256 amount) internal {
        require(amount >= MIN_DEPOSIT, "Must contribute minimum amount to join");
        require(!participants[newParticipant].isActive, "Already a participant");
        require(getActiveParticipantsCount() < MAX_PARTICIPANTS, "Max participants reached");
        require(amount <= MAX_INDIVIDUAL_BALANCE, "Initial deposit exceeds maximum limit");
        
        participants[newParticipant] = Participant({
            balance: amount,
            isActive: true,
            joinedTimestamp: block.timestamp
        });
        
        totalFunds += amount;
        emit ParticipantJoined(newParticipant, amount);
    }
    
    // Проверка и исполнение предложения
    function _checkAndExecuteProposal(uint256 proposalId) internal {
        Proposal storage proposal = proposals[proposalId];
        
        if (proposal.executed || block.timestamp <= proposal.creationTime + VOTING_DURATION) {
            return;
        }
        
        uint256 totalVotes = proposal.votesFor + proposal.votesAgainst;
        if (totalVotes == 0) {
            return;
        }
        
        uint256 approvalPercent = (proposal.votesFor * 100) / totalVotes;
        
        if (approvalPercent >= VOTING_THRESHOLD_PERCENT) {
            _executeProposal(proposalId);
        }
    }
    
    // Исполнение предложения
    function _executeProposal(uint256 proposalId) internal {
        Proposal storage proposal = proposals[proposalId];
        
        require(!proposal.executed, "Already executed");
        require(block.timestamp > proposal.creationTime + VOTING_DURATION, "Voting still active");
        
        uint256 totalVotes = proposal.votesFor + proposal.votesAgainst;
        require(totalVotes > 0, "No votes cast");
        
        uint256 approvalPercent = (proposal.votesFor * 100) / totalVotes;
        require(approvalPercent >= VOTING_THRESHOLD_PERCENT, "Not enough support");
        
        proposal.executed = true;
        
        if (proposal.proposalType == ProposalType.ADD_BENEFICIARY) {
            require(beneficiaries.length < MAX_BENEFICIARIES, "Max beneficiaries reached");
            require(!_isActiveBeneficiary(proposal.beneficiaryAddress), "Beneficiary already exists");
            
            beneficiaries.push(Beneficiary({
                name: proposal.beneficiaryName,
                wallet: proposal.beneficiaryAddress,
                isActive: true,
                addedTimestamp: block.timestamp
            }));
            emit BeneficiaryAdded(proposal.beneficiaryName, proposal.beneficiaryAddress);
        } else {
            for (uint256 i = 0; i < beneficiaries.length; i++) {
                if (beneficiaries[i].wallet == proposal.beneficiaryAddress && beneficiaries[i].isActive) {
                    beneficiaries[i].isActive = false;
                    emit BeneficiaryRemoved(proposal.beneficiaryName, proposal.beneficiaryAddress);
                    break;
                }
            }
        }
    }
    
    // Проверка активного подопечного
    function _isActiveBeneficiary(address beneficiaryAddress) internal view returns (bool) {
        for (uint256 i = 0; i < beneficiaries.length; i++) {
            if (beneficiaries[i].wallet == beneficiaryAddress && beneficiaries[i].isActive) {
                return true;
            }
        }
        return false;
    }
    
    // Публичные функции
    
    // Участие в фонде (вступление)
    function joinFund() external payable {
        require(!participants[msg.sender].isActive, "Already a participant");
        _autoJoinFund(msg.sender, msg.value);
    }
    
    // Пополнение счета
    function deposit() external payable onlyParticipant {
        require(msg.value > 0, "Must deposit positive amount");
        _processDeposit(msg.sender, msg.value);
        emit FundsDeposited(msg.sender, msg.value, participants[msg.sender].balance);
    }
    
    // Пополнение счета с рефералом
    function depositWithReferral(address referrer) external payable onlyParticipant {
        require(msg.value >= MIN_DEPOSIT, "Deposit too small");
        require(referrer != msg.sender, "Cannot refer yourself");
        
        // Основной депозит
        _processDeposit(msg.sender, msg.value);
        
        // Реферальный бонус (1%)
        if (referrer != address(0) && participants[referrer].isActive) {
            uint256 referralBonus = msg.value / 100;
            
            // Начисление бонуса рефереру
            participants[referrer].balance += referralBonus;
            totalFunds += referralBonus;
            
            emit ReferralBonus(referrer, msg.sender, referralBonus);
        }
        
        emit FundsDeposited(msg.sender, msg.value, participants[msg.sender].balance);
    }
    
    // Вывод средств участником
    function withdraw(uint256 amount) external onlyParticipant {
        require(amount > 0, "Amount must be positive");
        require(participants[msg.sender].balance >= amount, "Insufficient balance");
        
        // Проверка, что после вывода остается достаточно для минимального баланса (опционально)
        uint256 minBalance = 0.001 ether;
        require(
            participants[msg.sender].balance - amount >= minBalance || 
            participants[msg.sender].balance - amount == 0,
            "Balance too low after withdrawal"
        );
        
        participants[msg.sender].balance -= amount;
        totalFunds -= amount;
        
        (bool success, ) = msg.sender.call{value: amount}("");
        require(success, "Transfer failed");
        
        emit FundsWithdrawn(msg.sender, amount);
    }
    
    // Предложение добавить подопечного
    function proposeAddBeneficiary(string memory name, address beneficiaryAddress) external onlyParticipant {
        require(beneficiaryAddress != address(0), "Invalid address");
        require(!_isActiveBeneficiary(beneficiaryAddress), "Beneficiary already exists");
        
        proposalCount++;
        Proposal storage newProposal = proposals[proposalCount];
        
        newProposal.proposalId = proposalCount;
        newProposal.proposalType = ProposalType.ADD_BENEFICIARY;
        newProposal.beneficiaryName = name;
        newProposal.beneficiaryAddress = beneficiaryAddress;
        newProposal.creationTime = block.timestamp;
        newProposal.proposer = msg.sender;
        
        emit BeneficiaryProposed(
            proposalCount,
            ProposalType.ADD_BENEFICIARY,
            name,
            beneficiaryAddress,
            msg.sender
        );
    }
    
    // Предложение удалить подопечного
    function proposeRemoveBeneficiary(uint256 beneficiaryIndex) external onlyParticipant {
        require(beneficiaryIndex < beneficiaries.length, "Invalid beneficiary index");
        require(beneficiaries[beneficiaryIndex].isActive, "Beneficiary already inactive");
        
        proposalCount++;
        Proposal storage newProposal = proposals[proposalCount];
        
        newProposal.proposalId = proposalCount;
        newProposal.proposalType = ProposalType.REMOVE_BENEFICIARY;
        newProposal.beneficiaryName = beneficiaries[beneficiaryIndex].name;
        newProposal.beneficiaryAddress = beneficiaries[beneficiaryIndex].wallet;
        newProposal.creationTime = block.timestamp;
        newProposal.proposer = msg.sender;
        
        emit BeneficiaryProposed(
            proposalCount,
            ProposalType.REMOVE_BENEFICIARY,
            beneficiaries[beneficiaryIndex].name,
            beneficiaries[beneficiaryIndex].wallet,
            msg.sender
        );
    }
    
    // Голосование за предложение
    function vote(uint256 proposalId, bool support) external onlyParticipant {
        Proposal storage proposal = proposals[proposalId];
        
        require(proposal.proposalId != 0, "Proposal does not exist");
        require(!proposal.executed, "Proposal already executed");
        require(block.timestamp <= proposal.creationTime + VOTING_DURATION, "Voting period ended");
        require(!proposal.hasVoted[msg.sender], "Already voted");
        
        proposal.hasVoted[msg.sender] = true;
        proposal.totalVoters++;
        
        if (support) {
            proposal.votesFor += participants[msg.sender].balance;
        } else {
            proposal.votesAgainst += participants[msg.sender].balance;
        }
        
        emit Voted(proposalId, msg.sender, support);
        
        // Автоматическая проверка исполнения (не блокирующая)
        if (block.timestamp > proposal.creationTime + VOTING_DURATION) {
            _checkAndExecuteProposal(proposalId);
        }
    }
    
    // Ручное исполнение предложения
    function executeProposal(uint256 proposalId) external {
        Proposal storage proposal = proposals[proposalId];
        
        require(!proposal.executed, "Already executed");
        require(block.timestamp > proposal.creationTime + VOTING_DURATION, "Voting still active");
        
        _checkAndExecuteProposal(proposalId);
    }
    
    // Выплата подопечным
    function executePayout() external {
        uint256 activeBeneficiaries = getActiveBeneficiariesCount();
        require(activeBeneficiaries > 0, "No active beneficiaries");
        
        uint256 totalPayout = FIXED_PAYMENT * activeBeneficiaries;
        require(totalFunds >= totalPayout, "Insufficient total funds");
        
        // Проверка, что прошел хотя бы 1 месяц с последней выплаты
        require(block.timestamp >= lastPayoutDate + 30 days, "Payout can be made once per month");
        
        // Рассчет коэффициента списания
        uint256 reductionRatio = (totalPayout * 1e18) / totalFunds;
        
        // Выплата каждому активному подопечному
        for (uint256 i = 0; i < beneficiaries.length; i++) {
            if (beneficiaries[i].isActive) {
                (bool success, ) = beneficiaries[i].wallet.call{value: FIXED_PAYMENT}("");
                require(success, "Transfer to beneficiary failed");
            }
        }
        
        // Уменьшение балансов всех участников пропорционально
        // Внимание: в production нужен более эффективный подход для итерации
        // Для демонстрации используем массив известных адресов
        address[] memory participantList = getParticipantAddresses();
        
        for (uint256 i = 0; i < participantList.length; i++) {
            address participantAddr = participantList[i];
            if (participants[participantAddr].isActive && participants[participantAddr].balance > 0) {
                uint256 reduction = (participants[participantAddr].balance * reductionRatio) / 1e18;
                participants[participantAddr].balance -= reduction;
            }
        }
        
        totalFunds -= totalPayout;
        lastPayoutDate = block.timestamp;
        
        emit PayoutExecuted(FIXED_PAYMENT, totalPayout);
    }
    
    // Вспомогательные функции
    
    // Получение количества активных подопечных
    function getActiveBeneficiariesCount() public view returns (uint256) {
        uint256 count = 0;
        for (uint256 i = 0; i < beneficiaries.length; i++) {
            if (beneficiaries[i].isActive) {
                count++;
            }
        }
        return count;
    }
    
    // Получение количества активных участников
    function getActiveParticipantsCount() public view returns (uint256) {
        uint256 count = 0;
        // Внимание: это демонстрационная функция
        // В реальном контракте нужно хранить отдельный массив адресов
        return count;
    }
    
    // Получение списка адресов участников (упрощенная версия)
    function getParticipantAddresses() public view returns (address[] memory) {
        // Внимание: эта функция не будет работать корректно в production
        // В реальном контракте нужно хранить отдельный массив адресов участников
        address[] memory emptyArray = new address[](0);
        return emptyArray;
    }
    
    // Получение всех подопечных
    function getBeneficiaries() external view returns (Beneficiary[] memory) {
        return beneficiaries;
    }
    
    // Получение информации о голосовании
    function getProposalVotes(uint256 proposalId) external view returns (
        uint256 votesFor,
        uint256 votesAgainst,
        uint256 totalVoters,
        bool executed,
        uint256 endTime
    ) {
        Proposal storage proposal = proposals[proposalId];
        require(proposal.proposalId != 0, "Proposal does not exist");
        
        return (
            proposal.votesFor,
            proposal.votesAgainst,
            proposal.totalVoters,
            proposal.executed,
            proposal.creationTime + VOTING_DURATION
        );
    }
    
    // Принудительное исполнение просроченных предложений
    function executeExpiredProposals(uint256[] calldata proposalIds) external {
        for (uint256 i = 0; i < proposalIds.length; i++) {
            _checkAndExecuteProposal(proposalIds[i]);
        }
    }
    
    // Получение информации о фонде
    function getFundInfo() external view returns (
        uint256 totalActiveBeneficiaries,
        uint256 nextPayoutDate,
        uint256 requiredForNextPayout,
        uint256 contractBalance
    ) {
        return (
            getActiveBeneficiariesCount(),
            lastPayoutDate + 30 days,
            FIXED_PAYMENT * getActiveBeneficiariesCount(),
            address(this).balance
        );
    }
    
    // Получение баланса участника
    function getParticipantBalance(address participant) external view returns (uint256) {
        return participants[participant].balance;
    }
    
    // Fallback функция для приема ether
    receive() external payable {
        // Если отправитель уже участник - пополняем счет
        if (participants[msg.sender].isActive) {
            require(msg.value >= MIN_DEPOSIT, "Deposit too small");
            _processDeposit(msg.sender, msg.value);
            emit FundsDeposited(msg.sender, msg.value, participants[msg.sender].balance);
        } else {
            // Автоматическая регистрация при первом депозите
            _autoJoinFund(msg.sender, msg.value);
        }
    }
    
    // Функция для администратора (опционально)
    
    // Изменение админа (только текущий админ)
    function transferAdmin(address newAdmin) external onlyAdmin {
        require(newAdmin != address(0), "Invalid address");
        admin = newAdmin;
    }
    
    // Экстренная остановка выплат (только админ)
    function emergencyPause() external onlyAdmin {
        // Здесь можно добавить логику паузы
        // Например, установить флаг paused = true
    }
    
    // Возврат средств в экстренной ситуации (только админ)
    function emergencyWithdraw() external onlyAdmin {
        // Только если нет активных подопечных
        require(getActiveBeneficiariesCount() == 0, "Active beneficiaries exist");
        
        uint256 contractBalance = address(this).balance;
        (bool success, ) = admin.call{value: contractBalance}("");
        require(success, "Emergency withdrawal failed");
    }
}