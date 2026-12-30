"""Scripted loopback model for Ask Cultr checks. Run with a port number."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import sys
import time


def tool_call(name, args, call_id="lookup"):
    return {"content": None, "tool_calls": [{"id": call_id, "type": "function",
            "function": {"name": name, "arguments": json.dumps(args)}}]}


def model_reply(request):
    if not request.get("tools"):
        return {"content": f"Synthetic reply from {request['model']}."}
    tools = {entry["function"]["name"]: entry["function"] for entry in request["tools"]}
    if set(tools) == {"list_cultures"}:
        messages = request["messages"]
        assert messages[0] == {"role": "user", "content":
            "Call list_cultures once with search set to DEMO-1. Then reply with only the code from the result."}
        assert tools["list_cultures"]["parameters"]["required"] == ["search"]
        if request["model"] == "fast":
            return {"content": "Synthetic text without a tool call."}
        lookup = tool_call("list_cultures", {"search": "DEMO-1"})
        if len(messages) == 1:
            return lookup
        assert len(messages) == 3 and messages[1] == {"role": "assistant", **lookup}
        assert messages[2]["role"] == "tool" and messages[2]["tool_call_id"] == "lookup"
        result = json.loads(messages[2]["content"])
        assert set(result) == {"code"} and result["code"].startswith("TEST-")
        return {"content": result["code"]}
    assert set(tools) == {"list_cultures", "search_records", "get_culture_history",
                          "get_reference_data", "get_review_snapshot", "get_cultr_help", "request_form"}
    assert "group_id" in tools["list_cultures"]["parameters"]["properties"]
    messages = request["messages"]
    current = next(m for m in reversed(messages) if m["role"] == "user")
    context = json.loads(current["content"])
    # Form attachments belong only to the current question, never replayed pages.
    assert all("unsaved_form" not in m["content"] for m in messages if m is not current and m["role"] == "user")
    draft = context.get("unsaved_form")
    if context["question"].startswith("Form "):
        args = json.loads(context["question"][5:])
        if args.pop("delay", False):
            time.sleep(1)
        return tool_call("request_form", args)
    if context["question"] == "What else do I need to enter?":
        assert "Regroup" in draft["title"] and "unsent-form-value" in json.dumps(draft)
        assert "private-" not in json.dumps(draft)
        if messages[-1]["role"] != "tool":
            return tool_call("get_cultr_help", {"topic": "Regroup"})
        assert "Original group label" in json.loads(messages[-1]["content"])["text"]
        return {"content": "Review the proposed group label before saving."}
    if context["question"] == "What fields are attached?":
        if not draft:
            return {"content": "No form."}
        assert not draft["partial"]
        fields = {}
        for item in draft["fields"]:
            assert item["label"] not in fields, f"Duplicate field: {item['label']}"
            fields[item["label"]] = item["value"]
        if "Regroup" in draft["title"]:
            assert "H11" in draft["title"] and fields["Original group label"] == "unsent-form-value"
            if "Note" in fields:
                assert fields["Note"] == "private-form-note" and fields["Performed by"] == "private-operator"
                return {"content": "Regroup with extras."}
            assert "Performed by" not in fields
            return {"content": "Regroup only."}
        if "End" in draft["title"]:
            assert fields["Number of dishes"] == "2", fields
            return {"content": "End with 2 dishes."}
        if draft["title"] == "Observe / Feed · H13":
            if "Notes" not in fields:
                assert "Keep as note" not in fields
                return {"content": "No note fields."}
            assert fields["Notes"] == "private-form-note" and fields["Keep as note"] == "Yes"
            return {"content": "Standalone note."}
        if "Passage" in draft["title"]:
            assert fields["Destination 1 · Number of dishes"] == "3"
            assert fields["Destination 2 · Number of dishes"] == "5"
            return {"content": "Two destinations."}
        if draft["title"] in ("Add items", "Reuse in Plans"):
            if fields["Item 1 · Item"] == "Freeze":
                assert fields["Item 1 · Contents per vial"] == "Well equivalents", fields
                assert "draft:" not in json.dumps(fields)
                return {"content": "Freeze by well equivalents."}
            if fields["Item 1 · Item"] == "Passage":
                for index, (label, amount) in enumerate([("Alpha", "2"), ("Beta", "4")], 1):
                    prefix = f"Item 1 · Destination {index} · "
                    assert fields[prefix + "Planned group label"] == label
                    assert fields[prefix + "Number of vessels"] == amount
                return {"content": "Two planned destinations."}
            assert fields["Item 3 · Task"] == "Ordinary task"
            note = "Images filed under U01."
            if note not in json.dumps(draft):
                return {"content": "Ordinary task only."}
            assert fields["Item 1 · Task"] == fields["Item 2 · Task"] == note
            return {"content": "Both note titles and ordinary task."}
        assert draft["title"] == "Preview · Add items" and fields["Plan name"] == "unsent-form-value", fields
        assert "group_id" not in context["page"]
        assert fields["Item 1 · Planned group label"] == "New draft"
        assert fields["Item 1 · Item"] == "Observation" and "private-form-note" not in json.dumps(draft), fields
        return {"content": "Schedule only."}
    if context["question"] == "How do I rename a group?":
        if messages[-1]["role"] != "tool":
            assert "Regroup" in tools["get_cultr_help"]["parameters"]["properties"]["topic"]["enum"]
            return tool_call("get_cultr_help", {"topic": "Regroup"})
        result = json.loads(messages[-1]["content"])
        assert result["topic"] == "Regroup" and "Original group label" in result["text"]
        return {"content": "Open **More actions** → **Regroup**, change **Original group label** and save."}
    if context["question"] == "Which page is open?":
        return {"content": context["page"]["name"]}
    if context["question"] == "Show the full list.":
        return {"content": "H11, H13 and", "finish_reason": "length"}
    if context["question"] == "Private question":
        return {"content": "Private reply"}
    if context["question"].startswith("Repeat this text.\n"):
        return {"content": context["question"].split("\n", 1)[1]}
    if context["question"] == "How have live cells/mL changed in active suspension groups?":
        if messages[-1]["role"] != "tool":
            props = tools["list_cultures"]["parameters"]["properties"]
            assert set(props["culture_mode"]["enum"]) == {"adherent", "suspension"}
            return tool_call("list_cultures", {"culture_mode": "suspension", "status": "active"})
        result = json.loads(messages[-1]["content"])
        if messages[-1]["tool_call_id"] == "lookup":
            group, = result["cultures"]
            assert group["culture_mode"] == "suspension" and group["status"] == "active"
            return tool_call("get_culture_history", {"group_id": group["id"], "order": "asc"}, "history")
        assert messages[-1]["tool_call_id"] == "history"
        observations = [e for e in result["events"] if e["kind"] == "observe"]
        readings = [f"{e['live_cells_ml']:,.0f} live cells/mL on {e['occurred_at'][:10]}" for e in observations]
        return {"content": observations[0]["history_group_label"] + " recorded " + ", then ".join(readings) + "."}
    latest = context["question"] in ("When was this group last observed?", "When was H11 last observed?")
    invalid_kind = context["question"] == "Check for observations."
    if messages[-1]["role"] == "tool":
        assert messages[-1]["tool_call_id"] == "lookup"
        result = json.loads(messages[-1]["content"])
        if invalid_kind:
            assert result["field"] == "kind" and "observe" in result["error"]
            return {"content": "No observations found."}  # Cultr must reject this unsupported claim.
        groups = result["cultures"]
        if latest:
            group, = groups
            date = group["last_observed_at"][:10]
            pct = group["last_confluence_pct"]
            if request["model"] == "fast":
                return {"content": f"{group['label']} was last observed on {date} at {pct}% confluence."}
            return {"content": f"The latest observation for {group['label']} recorded {pct}% on {date}."}
        group = next(g for g in groups if g["id"] == context["page"]["group_id"])
        previous = [m["content"] for m in messages if m["role"] == "assistant" and m.get("content")]
        return {"content": " then ".join(previous + [group["label"]])}
    if context["question"] == "Create a draft.":
        name = "preview_operation"
        args = {"operation": {"kind": "register_cell_line", "name": "Unwanted draft"}}
    elif invalid_kind:
        name = "search_records"
        args = {"domain": "events", "kind": "observation"}
    elif latest:
        if draft and "group_id" not in context["page"]:
            assert draft["title"] == "Reuse in Plans"
            assert "group_ids" not in context["page"]
            return {"content": "Which group do you mean?"}
        name = "list_cultures"
        args = ({"search": "H11"} if "H11" in context["question"]
                else {"group_id": context["page"]["group_id"]})
        args.update(status="all", fields=["id", "label", "last_observed_at", "last_confluence_pct"])
    else:
        name = "list_cultures"
        args = {"search": "H1", "fields": ["id", "label"]}
    return tool_call(name, args)


class ModelAPI(BaseHTTPRequestHandler):
    models = ("good", "fast", "slow", "busy", "invalid", "denied")
    requests = []
    efforts = []
    pending = set()

    def log_message(self, *args):
        pass

    def reply(self, value, status=200):
        body = json.dumps(value).encode()
        try:
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        except ConnectionError:
            pass  # The client can cancel a delayed request.

    def do_GET(self):
        if self.path == "/v1/models":
            self.reply({"object": "list", "data": [{"id": name} for name in self.models]})
        elif self.path == "/requests":
            self.reply(self.requests)
        elif self.path == "/efforts":
            self.reply(self.efforts)
        elif self.path == "/pending":
            self.reply(bool(self.pending))
        else:
            self.send_error(404)

    def do_POST(self):
        if self.path != "/v1/chat/completions":
            self.send_error(404)
            return
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        model = request.get("model")
        self.requests.append(model)
        effort = request.get("reasoning_effort", "omitted")
        self.efforts.append(effort)
        if model == "fast" and effort == "max" and request.get("tools"):
            self.reply({"error": {"param": "reasoning_effort", "message": "Synthetic provider error"}}, 400)
            return
        if model == "slow":
            self.pending.add(self)
            time.sleep(5)
            self.pending.remove(self)
        if model not in ("good", "fast", "slow") or not request.get("messages"):
            status = {"busy": 429, "denied": 401}.get(model, 400)
            self.reply({"error": {"message": "Synthetic provider error"}}, status)
            return
        message = {"role": "assistant", **model_reply(request)}
        reason = message.pop("finish_reason", "tool_calls" if "tool_calls" in message else "stop")
        self.reply({"choices": [{"index": 0, "message": message, "finish_reason": reason}],
                    "usage": {"prompt_tokens": 21, "completion_tokens": 11, "total_tokens": 32,
                              "completion_tokens_details": {"reasoning_tokens": 4},
                              "other": "Synthetic provider error"}})


if __name__ == "__main__":
    with ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), ModelAPI) as server:
        server.serve_forever()
