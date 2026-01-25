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
    
    // Структуры
    // Упрощенные структуры без isActive
    struct Beneficiary {
        string name;
        address wallet;
        uint256 addedTimestamp;
    }

    struct Participant {
        uint256 balance;
        uint256 joinedTimestamp;
    }

    // Измененные массивы для хранения активных записей
    address[] private activeParticipants;
    address[] private activeBeneficiaries;

    // Маппинги для быстрого доступа к данным
    mapping(address => Participant) public participants; // Только для активных участников
    mapping(address => bool) public isActiveParticipant;
    mapping(address => bool) public isActiveBeneficiary;
    mapping(address => Beneficiary) public beneficiariesInfo; // Только для активных подопечных
    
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
    //mapping(address => Participant) public participants;
    Beneficiary[] public beneficiaries;
    uint256 public totalFunds;
    uint256 public lastPayoutDate;
    
    // Система предложений
    uint256 public proposalCount;
    mapping(uint256 => Proposal) public proposals;
    
    // События
    event ParticipantJoined(address indexed participant, uint256 amount);
    event FundsDeposited(address indexed participant, uint256 amount, uint256 newTotalBalance);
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

    event ParticipantRemoved(address indexed participant, uint256 refundedAmount);
    event ParticipantLeft(address indexed participant, uint256 refundedAmount);
    
    // Модификаторы
    modifier onlyAdmin() {
        require(msg.sender == admin, "Only admin can call this");
        _;
    }
    
    // Модификатор для проверки активного участника
    modifier onlyActiveParticipant() {
        require(isActiveParticipant[msg.sender], "Only active participants can call this");
        _;
    }

    // Модификатор для проверки, что адрес не является участником
    modifier notAParticipant(address _address) {
        require(!isActiveParticipant[_address], "Address is already a participant");
        _;
    }

    // Модификатор для проверки, что адрес не является подопечным
    modifier notABeneficiary(address _address) {
        require(!isActiveBeneficiary[_address], "Address is already a beneficiary");
        _;
    }
    
    constructor() {
        admin = msg.sender;
        lastPayoutDate = block.timestamp;
    }
    
    // Участие в фонде (вступление)
    function joinFund() external payable notAParticipant(msg.sender) {
        require(msg.value > 0, "Must contribute funds to join");
        require(activeParticipants.length < MAX_PARTICIPANTS, "Max participants reached");
        
        // Добавляем в массив активных участников
        activeParticipants.push(msg.sender);
        isActiveParticipant[msg.sender] = true;
        
        participants[msg.sender] = Participant({
            balance: msg.value,
            joinedTimestamp: block.timestamp
        });
        
        totalFunds += msg.value;
        emit ParticipantJoined(msg.sender, msg.value);
    }

    // Внутренняя функция для автоматической регистрации
    function _autoJoinFund(address newParticipant, uint256 amount) internal {
        require(amount > 0, "Must contribute funds to join");
        require(!isActiveParticipant[newParticipant], "Address is already a participant");
        require(getActiveParticipantsCount() < MAX_PARTICIPANTS, "Max participants reached");
        
        participants[newParticipant] = Participant({
            balance: amount,
        //    isActive: true,
            joinedTimestamp: block.timestamp
        });
        
        totalFunds += amount;
        emit ParticipantJoined(newParticipant, amount);
    }

    /*
    //Функция удаления участника
    function removeParticipant(address participant) external onlyAdmin {
        require(isActiveParticipant[participant], "Not an active participant");
        
        // Возвращаем остаток средств
        uint256 balance = participants[participant].balance;
        if (balance > 0) {
            participants[participant].balance = 0;
            totalFunds -= balance;
            
            (bool success, ) = participant.call{value: balance}("");
            require(success, "Transfer failed");
        }
        
        // Удаляем из массива активных участников
        for (uint256 i = 0; i < activeParticipants.length; i++) {
            if (activeParticipants[i] == participant) {
                // Меняем с последним элементом и удаляем
                activeParticipants[i] = activeParticipants[activeParticipants.length - 1];
                activeParticipants.pop();
                break;
            }
        }
        
        // Очищаем маппинги
        delete isActiveParticipant[participant];
        delete participants[participant];
        
        emit ParticipantRemoved(participant, balance);
    }

    // Или участник может выйти самостоятельно
    function leaveFund() external onlyActiveParticipant {
        // Возвращаем средства
        uint256 balance = participants[msg.sender].balance;
        participants[msg.sender].balance = 0;
        totalFunds -= balance;
        
        // Удаляем из массива
        for (uint256 i = 0; i < activeParticipants.length; i++) {
            if (activeParticipants[i] == msg.sender) {
                activeParticipants[i] = activeParticipants[activeParticipants.length - 1];
                activeParticipants.pop();
                break;
            }
        }
        
        // Очищаем маппинги
        delete isActiveParticipant[msg.sender];
        delete participants[msg.sender];
        
        // Отправляем средства
        if (balance > 0) {
            (bool success, ) = msg.sender.call{value: balance}("");
            require(success, "Transfer failed");
        }
        
        emit ParticipantLeft(msg.sender, balance);
    }
    */

    // Внутренняя функция для обработки депозита
    function _processDeposit(address participant, uint256 amount) internal {
        require(amount > 0, "Must deposit positive amount");
        
        participants[participant].balance += amount;
        totalFunds += amount;
        
        emit FundsDeposited(participant, amount, participants[participant].balance);
    }
    
    // Пополнение счета
    function deposit() external payable onlyActiveParticipant {
        _processDeposit(msg.sender, msg.value);
    }
    
    // Вывод средств участником
    function withdraw(uint256 amount) external onlyActiveParticipant {
        require(amount > 0, "Amount must be positive");
        require(participants[msg.sender].balance >= amount, "Insufficient balance");
        
        participants[msg.sender].balance -= amount;
        totalFunds -= amount;
        
        (bool success, ) = msg.sender.call{value: amount}("");
        require(success, "Transfer failed");
        
        emit FundsWithdrawn(msg.sender, amount);
    }
    
    // Предложение добавить подопечного
    function proposeAddBeneficiary(string memory name, address beneficiaryAddress) external onlyActiveParticipant {
        require(beneficiaries.length < MAX_BENEFICIARIES, "Max beneficiaries reached");
        require(beneficiaryAddress != address(0), "Invalid address");
        require(!isActiveBeneficiary[beneficiaryAddress], "Beneficiary already exists");
        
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
    function proposeRemoveBeneficiary(uint256 beneficiaryIndex) external onlyActiveParticipant {
        require(beneficiaryIndex < beneficiaries.length, "Invalid beneficiary index");
     //   require(beneficiaries[beneficiaryIndex].isActive, "Beneficiary already inactive");
        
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
    function vote(uint256 proposalId, bool support) external onlyActiveParticipant {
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
        
        // Автоматическое исполнение при достижении кворума
        checkAndExecuteProposal(proposalId);
    }
    
    // Проверка и исполнение предложения
    function checkAndExecuteProposal(uint256 proposalId) internal {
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
            executeProposal(proposalId);
        }
    }
    
    // Исполнение предложения
    function executeProposal(uint256 proposalId) public {
        Proposal storage proposal = proposals[proposalId];
        
        require(!proposal.executed, "Already executed");
        require(block.timestamp > proposal.creationTime + VOTING_DURATION, "Voting still active");
        
        uint256 totalVotes = proposal.votesFor + proposal.votesAgainst;
        require(totalVotes > 0, "No votes cast");
        
        uint256 approvalPercent = (proposal.votesFor * 100) / totalVotes;
        require(approvalPercent >= VOTING_THRESHOLD_PERCENT, "Not enough support");
        
        proposal.executed = true;
        
        if (proposal.proposalType == ProposalType.ADD_BENEFICIARY) {
            _addBeneficiary(proposal.beneficiaryName, proposal.beneficiaryAddress);
        } else {
            _removeBeneficiary(proposal.beneficiaryAddress);
        }
    }

    // Функция добавления подопечного после голосования
    function _addBeneficiary(string memory name, address beneficiaryAddress) internal {
        require(activeBeneficiaries.length < MAX_BENEFICIARIES, "Max beneficiaries reached");
        require(!isActiveBeneficiary[beneficiaryAddress], "Already a beneficiary");
        
        activeBeneficiaries.push(beneficiaryAddress);
        isActiveBeneficiary[beneficiaryAddress] = true;
        
        beneficiariesInfo[beneficiaryAddress] = Beneficiary({
            name: name,
            wallet: beneficiaryAddress,
            addedTimestamp: block.timestamp
        });
        
        emit BeneficiaryAdded(name, beneficiaryAddress);
    }

    // Функция удаления подопечного
    function _removeBeneficiary(address beneficiaryAddress) internal {
        require(isActiveBeneficiary[beneficiaryAddress], "Not an active beneficiary");
        
        // Удаляем из массива
        for (uint256 i = 0; i < activeBeneficiaries.length; i++) {
            if (activeBeneficiaries[i] == beneficiaryAddress) {
                activeBeneficiaries[i] = activeBeneficiaries[activeBeneficiaries.length - 1];
                activeBeneficiaries.pop();
                break;
            }
        }
        
        // Сохраняем информацию перед удалением для события
        string memory name = beneficiariesInfo[beneficiaryAddress].name;
        
        // Очищаем маппинги
        delete isActiveBeneficiary[beneficiaryAddress];
        delete beneficiariesInfo[beneficiaryAddress];
        
        emit BeneficiaryRemoved(name, beneficiaryAddress);
    }
    
    // Выплата подопечным (может быть вызвана любым участником)
    function executePayout() external {
        require(activeBeneficiaries.length > 0, "No active beneficiaries");
        require(totalFunds >= FIXED_PAYMENT * activeBeneficiaries.length, "Insufficient total funds");
        require(block.timestamp >= lastPayoutDate + 30 days, "Payout can be made once per month");
        
        uint256 totalPayout = FIXED_PAYMENT * activeBeneficiaries.length;
        uint256 reductionRatio = (totalPayout * 1e18) / totalFunds;
        
        // Выплата каждому активному подопечному
        for (uint256 i = 0; i < activeBeneficiaries.length; i++) {
            address beneficiaryAddr = activeBeneficiaries[i];
            (bool success, ) = beneficiaryAddr.call{value: FIXED_PAYMENT}("");
            require(success, "Transfer to beneficiary failed");
        }
        
        // Уменьшение балансов всех участников пропорционально
        for (uint256 i = 0; i < activeParticipants.length; i++) {
            address participantAddr = activeParticipants[i];
            uint256 reduction = (participants[participantAddr].balance * reductionRatio) / 1e18;
            participants[participantAddr].balance -= reduction;
        }
        
        totalFunds -= totalPayout;
        lastPayoutDate = block.timestamp;
        
        emit PayoutExecuted(FIXED_PAYMENT, totalPayout);
    }
    
    // Вспомогательные функции
    // Получение количества активных участников
    function getActiveParticipantsCount() public view returns (uint256) {
        return activeParticipants.length;
    }

    // Получение количества активных подопечных
    function getActiveBeneficiariesCount() public view returns (uint256) {
        return activeBeneficiaries.length;
    }
    
    // Получение списка активных участников
    function getActiveParticipants(uint256 page, uint256 pageSize) external view returns (address[] memory) {
        require(page > 0, "Page must be positive");
        uint256 start = (page - 1) * pageSize;
        require(start < activeParticipants.length, "Page out of range");
        
        uint256 end = start + pageSize;
        if (end > activeParticipants.length) {
            end = activeParticipants.length;
        }
        
        address[] memory result = new address[](end - start);
        for (uint256 i = start; i < end; i++) {
            result[i - start] = activeParticipants[i];
        }
        
        return result;
    }

    // Получение списка активных подопечных
    function getActiveBeneficiaries() external view returns (Beneficiary[] memory) {
        Beneficiary[] memory result = new Beneficiary[](activeBeneficiaries.length);
        
        for (uint256 i = 0; i < activeBeneficiaries.length; i++) {
            address beneficiaryAddr = activeBeneficiaries[i];
            result[i] = beneficiariesInfo[beneficiaryAddr];
        }
        
        return result;
    }
    
    /*
    function isActiveBeneficiary(address beneficiaryAddress) internal view returns (bool) {
        for (uint256 i = 0; i < beneficiaries.length; i++) {
            if (beneficiaries[i].wallet == beneficiaryAddress && beneficiaries[i].isActive) {
                return true;
            }
        }
        return false;
    }
    */
    
    /*
    function getBeneficiaries() external view returns (Beneficiary[] memory) {
        return beneficiaries;
    }
    */
    
    function getProposalVotes(uint256 proposalId) external view returns (
        uint256 votesFor,
        uint256 votesAgainst,
        uint256 totalVoters,
        bool executed
    ) {
        Proposal storage proposal = proposals[proposalId];
        return (
            proposal.votesFor,
            proposal.votesAgainst,
            proposal.totalVoters,
            proposal.executed
        );
    }
    
    // Функция для принудительного исполнения просроченных предложений
    function executeExpiredProposals(uint256[] calldata proposalIds) external {
        for (uint256 i = 0; i < proposalIds.length; i++) {
            checkAndExecuteProposal(proposalIds[i]);
        }
    }
    
    // Получение информации о контракте
    function getFundInfo() external view returns (
        uint256 totalParticipants,
        uint256 totalActiveBeneficiaries,
        uint256 nextPayoutDate,
        uint256 requiredForNextPayout
    ) {
        return (
            getActiveParticipantsCount(),
            getActiveBeneficiariesCount(),
            lastPayoutDate + 30 days,
            FIXED_PAYMENT * getActiveBeneficiariesCount()
        );
    }
    
    receive() external payable {
        // Если отправитель еще не участник - сначала регистрируем
        if (!isActiveParticipant[msg.sender]) {
            // Автоматически регистрируем как участника
            _autoJoinFund(msg.sender, msg.value);
        } else {
            // Если уже участник - пополняем счет
            _processDeposit(msg.sender, msg.value);
        }
    }

}
