(** The [skills] namespace of the npm package. *)

let to_json (guide : Guides.t) =
  Json.record
    [
      ("name", Json.text guide.name);
      ("description", Json.text guide.description);
      ("content", Json.text guide.content);
    ]

let questlogSkills = Json.list to_json Guides.all
let listQuestlogSkills () = Json.of_array (Array.copy (Json.to_array questlogSkills))

let getQuestlogSkillByName name =
  Given.nullable Fun.id
    (List.find_opt (fun skill -> Json.get skill "name" == name) (Json.items questlogSkills))

let defineQuestlogSkill (skill : Json.t) = skill
let skill (guide : Guides.t) = getQuestlogSkillByName (Json.text guide.name)
let archiveDeleteAndPruneSkill = skill Guides.archive_delete_and_prune
let chooseWorkShapeSkill = skill Guides.choose_work_shape
let clarifyAmbiguousRequestsSkill = skill Guides.clarify_ambiguous_requests
let closeWorkAndClaimOutcomesSkill = skill Guides.close_work_and_claim_outcomes
let createConcreteQuestSkill = skill Guides.create_concrete_quest
let detectSlipsAndStalenessSkill = skill Guides.detect_slips_and_staleness
let escalateAndUnblockSkill = skill Guides.escalate_and_unblock
let frameInitiativeQuestlineSkill = skill Guides.frame_initiative_questline
let handleExceptionsAndWeirdCasesSkill = skill Guides.handle_exceptions_and_weird_cases
let intakeTriageSkill = skill Guides.intake_triage
let maintainClearOwnershipSkill = skill Guides.maintain_clear_ownership
let manageApprovalsAndPromisesSkill = skill Guides.manage_approvals_and_promises
let planSuccessorWorkSkill = skill Guides.plan_successor_work
let planTimeCorrectlySkill = skill Guides.plan_time_correctly
let prioritizeAcrossStreamsSkill = skill Guides.prioritize_across_streams
let protectCapacityAndFocusSkill = skill Guides.protect_capacity_and_focus
let recoverFromModelingMistakesSkill = skill Guides.recover_from_modeling_mistakes
let reportStatusAndManageExpectationsSkill = skill Guides.report_status_and_manage_expectations
let reviseOrReshapeCommitmentSkill = skill Guides.revise_or_reshape_commitment
let runOperationalReviewSkill = skill Guides.run_operational_review
let runRecurringRhythmsSkill = skill Guides.run_recurring_rhythms
let searchAndRetrieveContextSkill = skill Guides.search_and_retrieve_context
let sequenceWithUnlocksSkill = skill Guides.sequence_with_unlocks
let settleRumorIntoStructureSkill = skill Guides.settle_rumor_into_structure
let tagAndFilterPortfoliosSkill = skill Guides.tag_and_filter_portfolios
