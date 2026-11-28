#!/usr/bin/env python3
"""Хук Claude Code: обезличенный журнал активности агентов.

Формат и правила приватности: agent-activity-format.md (рядом с хуком)
Никогда не падает и ничего не печатает.
"""
import json
import os
import re
import sys
import time
from datetime import datetime, timezone
from urllib.parse import urlparse

SAFE_ID = re.compile(r"^[A-Za-z0-9_-]+$")
SAFE_TYPE = re.compile(r"^[A-Za-z0-9_.-]+$")
MAX_LINE = 4096
EVENTS = {
    "SessionStart": "session_start",
    "SubagentStart": "agent_start",
    "PreToolUse": "tool",
    "SubagentStop": "agent_stop",
    "Stop": "turn_end",
    "SessionEnd": "session_end",
}


def log_dir():
    d = os.environ.get("AGENT_ACTIVITY_DIR")
    if d:
        return os.path.expanduser(d)
    return os.path.expanduser("~/.claude/agent-activity")


def clip(s, n=80):
    s = re.sub(r"[\r\n]+", " ", str(s)).strip()
    return s[:n]


def now_iso():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"


def as_str(v):
    return v if isinstance(v, str) else ""


def base_name(path):
    path = as_str(path).rstrip("/\\")
    return re.split(r"[/\\]", path)[-1] if path else ""


def tool_label(name, ti):
    if not isinstance(ti, dict):
        ti = {}
    if name in ("Write", "Edit", "Read", "NotebookEdit"):
        fp = as_str(ti.get("file_path")) or as_str(ti.get("notebook_path"))
        return clip(base_name(fp)) or name
    if name == "Bash":
        d = as_str(ti.get("description")).strip()
        return clip(d) if d else "Команда в терминале"
    if name in ("Grep", "Glob"):
        return "Поиск по файлам"
    if name == "WebSearch":
        return "Поиск в интернете"
    if name == "WebFetch":
        try:
            host = urlparse(as_str(ti.get("url"))).hostname or ""
        except Exception:
            host = ""
        return clip(host) or name
    if name == "Agent":
        desc = as_str(ti.get("description")).strip()
        st = as_str(ti.get("subagent_type")).strip()
        s = "Запуск: " + desc if desc else "Запуск агента"
        if st:
            s += " (" + st + ")"
        return clip(s)
    if name == "SendMessage":
        return "Сообщение агенту"
    if name == "Skill":
        sk = as_str(ti.get("skill")).strip()
        return clip("Скилл " + sk) if sk else "Скилл"
    if name == "SubagentHandback":
        return "Сдал отчёт"
    return clip(name)


def read_title(data, agent_id):
    try:
        tp = as_str(data.get("transcript_path"))
        sid = as_str(data.get("session_id"))
        if not tp or not SAFE_TYPE.match(agent_id):
            return None
        p = os.path.join(os.path.dirname(tp), sid, "subagents",
                         "agent-" + agent_id + ".meta.json")
        with open(p, "r", encoding="utf-8") as f:
            d = json.load(f)
        t = d.get("description") if isinstance(d, dict) else None
        return clip(t, 200) if isinstance(t, str) and t.strip() else None
    except Exception:
        return None


def read_model_alias(agent_type):
    try:
        if not SAFE_TYPE.match(agent_type):
            return None
        p = os.path.expanduser("~/.claude/agents/%s.md" % agent_type)
        with open(p, "r", encoding="utf-8") as f:
            first = f.readline()
            if first.strip() != "---":
                return None
            for line in f:
                if line.strip() == "---":
                    break
                m = re.match(r"^model:\s*(.+?)\s*$", line)
                if m:
                    v = m.group(1).strip("'\"")
                    return v if re.match(r"^[A-Za-z0-9_.\-\[\]]+$", v) else None
    except Exception:
        pass
    return None


def scan_transcript(path):
    """Возвращает (model, tokens) по транскрипту; usage — один раз на message.id."""
    model = None
    usage = {}
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            for line in f:
                if '"assistant"' not in line:
                    continue
                try:
                    o = json.loads(line)
                except Exception:
                    continue
                if not isinstance(o, dict) or o.get("type") != "assistant":
                    continue
                m = o.get("message")
                if not isinstance(m, dict):
                    continue
                mdl = m.get("model")
                if isinstance(mdl, str) and mdl and mdl != "<synthetic>":
                    model = mdl
                else:
                    continue
                u = m.get("usage")
                mid = m.get("id")
                if isinstance(u, dict) and isinstance(mid, str):
                    usage[mid] = u
    except Exception:
        pass
    tot = {"in": 0, "cw": 0, "cr": 0, "out": 0}
    keys = (("in", "input_tokens"), ("cw", "cache_creation_input_tokens"),
            ("cr", "cache_read_input_tokens"), ("out", "output_tokens"))
    for u in usage.values():
        for k, src in keys:
            v = u.get(src)
            if isinstance(v, int) and not isinstance(v, bool):
                tot[k] += v
    return model, tot


def write_line(d, sid, rec):
    line = json.dumps(rec, ensure_ascii=False, separators=(",", ":"))
    # лимит 4 КБ: при превышении укорачиваем свободные текстовые поля
    for key in ("title", "label"):
        if len(line.encode("utf-8")) + 1 <= MAX_LINE:
            break
        if isinstance(rec.get(key), str):
            rec[key] = rec[key][:20]
            line = json.dumps(rec, ensure_ascii=False, separators=(",", ":"))
    data = (line + "\n").encode("utf-8")
    if len(data) > MAX_LINE:
        return
    if not os.path.isdir(d):
        os.makedirs(d, mode=0o700, exist_ok=True)
    # Защита: папка журнала не должна быть ссылкой на другое место,
    # а файл журнала — ссылкой на чужой файл (O_NOFOLLOW).
    if os.path.islink(d.rstrip("/")):
        return
    fd = os.open(os.path.join(d, sid + ".jsonl"),
                 os.O_WRONLY | os.O_APPEND | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    try:
        os.write(fd, data)
    finally:
        os.close(fd)


def cleanup(d):
    cutoff = time.time() - 7 * 86400
    try:
        names = os.listdir(d)
    except Exception:
        return
    for n in names:
        if not n.endswith(".jsonl"):
            continue
        p = os.path.join(d, n)
        try:
            if os.path.isfile(p) and os.path.getmtime(p) < cutoff:
                os.remove(p)
        except Exception:
            pass


def main():
    raw = sys.stdin.read()
    if not raw.strip():
        return
    data = json.loads(raw)
    if not isinstance(data, dict):
        return
    ev = EVENTS.get(data.get("hook_event_name"))
    if not ev:
        return
    sid = data.get("session_id")
    if not isinstance(sid, str) or not SAFE_ID.match(sid):
        return

    agent_id = as_str(data.get("agent_id"))
    agent_type = as_str(data.get("agent_type"))
    rec = {"v": 1, "t": now_iso(), "e": ev, "s": sid,
           "p": base_name(data.get("cwd"))}
    d = log_dir()

    if ev == "session_start":
        mdl = data.get("model")
        rec["model"] = mdl if isinstance(mdl, str) and mdl else None
        if not os.path.isdir(d):
            os.makedirs(d, mode=0o700, exist_ok=True)
        cleanup(d)
    elif ev == "agent_start":
        if not agent_id or not agent_type:
            return
        rec["a"] = agent_id
        rec["type"] = agent_type
        rec["title"] = read_title(data, agent_id)
        rec["model"] = read_model_alias(agent_type)
    elif ev == "tool":
        if agent_id and not agent_type:
            return
        name = as_str(data.get("tool_name"))
        if not name:
            return
        rec["a"] = agent_id or None
        rec["tool"] = clip(name)
        rec["label"] = tool_label(name, data.get("tool_input"))
    elif ev == "agent_stop":
        if not agent_id or not agent_type:
            return
        rec["a"] = agent_id
        rec["type"] = agent_type
        rec["title"] = read_title(data, agent_id)
        mdl, tok = None, {"in": 0, "cw": 0, "cr": 0, "out": 0}
        ap = as_str(data.get("agent_transcript_path"))
        if ap:
            mdl, tok = scan_transcript(ap)
        rec["model"] = mdl
        rec["tokens"] = tok
    elif ev == "turn_end":
        mdl, tok = None, {"in": 0, "cw": 0, "cr": 0, "out": 0}
        tp = as_str(data.get("transcript_path"))
        if tp:
            mdl, tok = scan_transcript(tp)
        rec["model"] = mdl
        rec["tokens"] = tok
    elif ev == "session_end":
        rec["reason"] = clip(as_str(data.get("reason")))

    write_line(d, sid, rec)


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass
    sys.exit(0)
