/** The `skills` namespace: guides for language models. */

declare const archiveDeleteAndPruneSkill: {
	name: string;
	description: string;
	content: string;
};

declare const chooseWorkShapeSkill: {
	name: string;
	description: string;
	content: string;
};

declare const clarifyAmbiguousRequestsSkill: {
	name: string;
	description: string;
	content: string;
};

declare const closeWorkAndClaimOutcomesSkill: {
	name: string;
	description: string;
	content: string;
};

declare const createConcreteQuestSkill: {
	name: string;
	description: string;
	content: string;
};

declare const detectSlipsAndStalenessSkill: {
	name: string;
	description: string;
	content: string;
};

declare const escalateAndUnblockSkill: {
	name: string;
	description: string;
	content: string;
};

declare const frameInitiativeQuestlineSkill: {
	name: string;
	description: string;
	content: string;
};

declare const handleExceptionsAndWeirdCasesSkill: {
	name: string;
	description: string;
	content: string;
};

declare const intakeTriageSkill: {
	name: string;
	description: string;
	content: string;
};

declare const maintainClearOwnershipSkill: {
	name: string;
	description: string;
	content: string;
};

declare const manageApprovalsAndPromisesSkill: {
	name: string;
	description: string;
	content: string;
};

declare const planSuccessorWorkSkill: {
	name: string;
	description: string;
	content: string;
};

declare const planTimeCorrectlySkill: {
	name: string;
	description: string;
	content: string;
};

declare const prioritizeAcrossStreamsSkill: {
	name: string;
	description: string;
	content: string;
};

declare const protectCapacityAndFocusSkill: {
	name: string;
	description: string;
	content: string;
};

declare const recoverFromModelingMistakesSkill: {
	name: string;
	description: string;
	content: string;
};

declare const reportStatusAndManageExpectationsSkill: {
	name: string;
	description: string;
	content: string;
};

declare const reviseOrReshapeCommitmentSkill: {
	name: string;
	description: string;
	content: string;
};

declare const runOperationalReviewSkill: {
	name: string;
	description: string;
	content: string;
};

declare const runRecurringRhythmsSkill: {
	name: string;
	description: string;
	content: string;
};

declare const searchAndRetrieveContextSkill: {
	name: string;
	description: string;
	content: string;
};

declare const sequenceWithUnlocksSkill: {
	name: string;
	description: string;
	content: string;
};

declare const settleRumorIntoStructureSkill: {
	name: string;
	description: string;
	content: string;
};

declare const questlogSkills: {
	name: string;
	description: string;
	content: string;
}[];

declare function listQuestlogSkills(): {
	name: string;
	description: string;
	content: string;
}[];

declare function getQuestlogSkillByName(name: string): {
	name: string;
	description: string;
	content: string;
} | null;

interface QuestlogSkill {
	name: string;
	description: string;
	content: string;
}

type QuestlogSkillRegistry = readonly QuestlogSkill[];

declare function defineQuestlogSkill<TSkill extends QuestlogSkill>(skill: TSkill): TSkill;

declare const tagAndFilterPortfoliosSkill: {
	name: string;
	description: string;
	content: string;
};

export {
	archiveDeleteAndPruneSkill,
	chooseWorkShapeSkill,
	clarifyAmbiguousRequestsSkill,
	closeWorkAndClaimOutcomesSkill,
	createConcreteQuestSkill,
	defineQuestlogSkill,
	detectSlipsAndStalenessSkill,
	escalateAndUnblockSkill,
	frameInitiativeQuestlineSkill,
	getQuestlogSkillByName,
	handleExceptionsAndWeirdCasesSkill,
	intakeTriageSkill,
	listQuestlogSkills,
	maintainClearOwnershipSkill,
	manageApprovalsAndPromisesSkill,
	planSuccessorWorkSkill,
	planTimeCorrectlySkill,
	prioritizeAcrossStreamsSkill,
	protectCapacityAndFocusSkill,
	questlogSkills,
	recoverFromModelingMistakesSkill,
	reportStatusAndManageExpectationsSkill,
	reviseOrReshapeCommitmentSkill,
	runOperationalReviewSkill,
	runRecurringRhythmsSkill,
	searchAndRetrieveContextSkill,
	sequenceWithUnlocksSkill,
	settleRumorIntoStructureSkill,
	tagAndFilterPortfoliosSkill,
};
export type { QuestlogSkill, QuestlogSkillRegistry };
