# Ordinary test entries go through the same preview and commit as the client.
record_fixture <- function(db,ctx,kind,...) {
  draft <- dispatch_tool(db,"preview_operation",list(operation=list(kind=kind,...)),ctx)
  dispatch_tool(db,"commit_operation",list(draft_id=draft$draft_id,request_id=new_id(db)),ctx)
}
