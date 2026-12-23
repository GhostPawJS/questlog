(** All tools, in the order in which they are published. *)

let all =
  [
    Tool_manage_hooks.tool;
    Tool_search_questlog.tool;
    Tool_review_questlog.tool;
    Tool_inspect_questlog_item.tool;
    Tool_capture_rumor.tool;
    Tool_shape_work.tool;
    Tool_plan_quest.tool;
    Tool_run_quest.tool;
    Tool_organize_work.tool;
    Tool_manage_repeatable.tool;
    Tool_tag_work.tool;
    Tool_reward_work.tool;
    Tool_retire_work.tool;
    Tool_due.tool;
  ]

let find name = List.find_opt (fun (tool : Tool.tool) -> tool.name = name) all
