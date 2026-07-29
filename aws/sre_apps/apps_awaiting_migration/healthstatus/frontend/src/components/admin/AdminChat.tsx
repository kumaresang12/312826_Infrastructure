import { useState, useRef, useEffect } from "react";
import api from "../../lib/api";

interface Message {
  role: "user" | "assistant" | "system";
  content: string;
  intent?: string;
  action?: string;
  confidence?: string;
  isError?: boolean;
}

interface ChatResponse {
  reply: string;
  intent?: string;
  action_taken?: string;
  result?: Record<string, unknown>;
  confidence?: string;
  clarification_needed?: string;
  model_used: string;
  dry_run: boolean;
}

interface ModelInfo {
  current: string;
  available: Record<string, { display: string; id: string }>;
}

const INTENT_LABELS: Record<string, string> = {
  create_incident: "🔴 Create incident",
  update_incident: "✏️ Update incident",
  create_maintenance: "🔧 Schedule maintenance",
  update_maintenance: "✏️ Update maintenance",
  general_question: "💬 Question",
  clarification_needed: "❓ Clarification needed",
  unknown_intent: "❓ Unknown",
  parse_error: "⚠️ Parse error",
};

const EXAMPLE_PROMPTS = [
  "Canvas is down in dev01, open a major incident",
  "Resolve the active Canvas incident in dev01",
  "Schedule maintenance for demo01 tonight 10pm to 11pm UTC for LiteLLM upgrade",
  "Mark the devops18 maintenance as completed",
  "What incidents are currently open?",
];

export default function AdminChat() {
  const [messages, setMessages] = useState<Message[]>([
    {
      role: "system",
      content: "Hi! I'm your platform admin assistant. Tell me what you need — I can create or update incidents, schedule maintenance windows, or answer questions about current status.",
    },
  ]);
  const [input, setInput] = useState("");
  const [loading, setLoading] = useState(false);
  const [selectedModel, setSelectedModel] = useState<"haiku" | "sonnet">("haiku");
  const [dryRun, setDryRun] = useState(false);
  const [modelInfo, setModelInfo] = useState<ModelInfo | null>(null);
  const bottomRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    api.get<ModelInfo>("/api/admin/chat/models").then(setModelInfo).catch(() => {});
  }, []);

  useEffect(() => {
    bottomRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages]);

  const historyForApi = messages
    .filter((m) => m.role !== "system")
    .map((m) => ({ role: m.role as "user" | "assistant", content: m.content }));

  const sendMessage = async (text: string) => {
    if (!text.trim() || loading) return;

    const userMsg: Message = { role: "user", content: text.trim() };
    setMessages((prev) => [...prev, userMsg]);
    setInput("");
    setLoading(true);

    try {
      const res = await api.post<ChatResponse>("/api/admin/chat", {
        message: text.trim(),
        history: historyForApi,
        model: selectedModel,
        dry_run: dryRun,
      });

      const assistantMsg: Message = {
        role: "assistant",
        content: res.reply,
        intent: res.intent,
        action: res.action_taken,
        confidence: res.confidence,
      };
      setMessages((prev) => [...prev, assistantMsg]);
    } catch (e: any) {
      setMessages((prev) => [
        ...prev,
        {
          role: "assistant",
          content: `Error: ${e.message || "Request failed"}`,
          isError: true,
        },
      ]);
    } finally {
      setLoading(false);
    }
  };

  const handleKeyDown = (e: React.KeyboardEvent<HTMLTextAreaElement>) => {
    if (e.key === "Enter" && !e.shiftKey) {
      e.preventDefault();
      sendMessage(input);
    }
  };

  // Render markdown-like bold (**text**) and inline code (`text`)
  const renderContent = (text: string) => {
    const parts = text.split(/(\*\*[^*]+\*\*|`[^`]+`)/g);
    return parts.map((part, i) => {
      if (part.startsWith("**") && part.endsWith("**")) {
        return <strong key={i}>{part.slice(2, -2)}</strong>;
      }
      if (part.startsWith("`") && part.endsWith("`")) {
        return <code key={i} className="bg-gray-100 text-gray-800 px-1 py-0.5 rounded text-[11px] font-mono">{part.slice(1, -1)}</code>;
      }
      return <span key={i}>{part}</span>;
    });
  };

  return (
    <div className="flex flex-col h-[600px]">
      {/* Toolbar */}
      <div className="flex items-center gap-4 mb-3 px-1">
        <div className="flex items-center gap-2">
          <span className="text-[11px] text-gray-500">Model:</span>
          {modelInfo ? (
            <select
              value={selectedModel}
              onChange={(e) => setSelectedModel(e.target.value as "haiku" | "sonnet")}
              className="text-xs border border-gray-200 rounded px-2 py-1"
            >
              {Object.entries(modelInfo.available).map(([key, m]) => (
                <option key={key} value={key}>{m.display}</option>
              ))}
            </select>
          ) : (
            <span className="text-xs text-gray-400">Claude 3.5 Haiku</span>
          )}
        </div>
        <label className="flex items-center gap-1.5 text-[11px] text-gray-500 cursor-pointer">
          <input
            type="checkbox"
            checked={dryRun}
            onChange={(e) => setDryRun(e.target.checked)}
            className="w-3 h-3"
          />
          Dry run (preview only)
        </label>
        <button
          onClick={() => setMessages([{
            role: "system",
            content: "Conversation cleared. How can I help?",
          }])}
          className="ml-auto text-[11px] text-gray-400 hover:text-gray-600"
        >
          Clear chat
        </button>
      </div>

      {/* Messages */}
      <div className="flex-1 overflow-y-auto space-y-3 pr-1">
        {messages.map((msg, i) => (
          <div key={i} className={`flex ${msg.role === "user" ? "justify-end" : "justify-start"}`}>
            {msg.role === "system" ? (
              <div className="w-full bg-blue-50 border border-blue-100 rounded-lg px-4 py-2.5 text-xs text-blue-700">
                {msg.content}
              </div>
            ) : msg.role === "user" ? (
              <div className="max-w-[80%] bg-teal-600 text-white rounded-2xl rounded-tr-sm px-4 py-2.5 text-[13px]">
                {msg.content}
              </div>
            ) : (
              <div className={`max-w-[85%] rounded-2xl rounded-tl-sm px-4 py-2.5 text-[13px] space-y-1 ${
                msg.isError
                  ? "bg-red-50 border border-red-200 text-red-700"
                  : "bg-gray-100 text-gray-800"
              }`}>
                <div className="leading-relaxed">{renderContent(msg.content)}</div>
                {(msg.intent || msg.action) && (
                  <div className="flex gap-2 mt-1.5 flex-wrap">
                    {msg.intent && (
                      <span className="text-[10px] bg-white/70 border border-gray-200 text-gray-500 px-1.5 py-0.5 rounded-full">
                        {INTENT_LABELS[msg.intent] || msg.intent}
                      </span>
                    )}
                    {msg.confidence && msg.confidence !== "high" && (
                      <span className={`text-[10px] px-1.5 py-0.5 rounded-full border ${
                        msg.confidence === "low"
                          ? "bg-amber-50 border-amber-200 text-amber-600"
                          : "bg-gray-50 border-gray-200 text-gray-500"
                      }`}>
                        confidence: {msg.confidence}
                      </span>
                    )}
                  </div>
                )}
              </div>
            )}
          </div>
        ))}
        {loading && (
          <div className="flex justify-start">
            <div className="bg-gray-100 rounded-2xl rounded-tl-sm px-4 py-3">
              <div className="flex gap-1 items-center">
                <div className="w-1.5 h-1.5 bg-gray-400 rounded-full animate-bounce" style={{ animationDelay: "0ms" }} />
                <div className="w-1.5 h-1.5 bg-gray-400 rounded-full animate-bounce" style={{ animationDelay: "150ms" }} />
                <div className="w-1.5 h-1.5 bg-gray-400 rounded-full animate-bounce" style={{ animationDelay: "300ms" }} />
              </div>
            </div>
          </div>
        )}
        <div ref={bottomRef} />
      </div>

      {/* Example prompts (shown when only system message) */}
      {messages.length === 1 && (
        <div className="py-2 flex flex-wrap gap-1.5">
          {EXAMPLE_PROMPTS.map((p) => (
            <button
              key={p}
              onClick={() => sendMessage(p)}
              className="text-[11px] bg-gray-50 border border-gray-200 text-gray-600 rounded-full px-3 py-1 hover:border-teal-300 hover:text-teal-700 transition-colors"
            >
              {p}
            </button>
          ))}
        </div>
      )}

      {/* Input */}
      <div className="mt-3 flex gap-2">
        <textarea
          value={input}
          onChange={(e) => setInput(e.target.value)}
          onKeyDown={handleKeyDown}
          placeholder="Describe what you want to do... (Enter to send, Shift+Enter for new line)"
          rows={2}
          className="flex-1 resize-none px-3 py-2 border border-gray-200 rounded-xl text-sm focus:outline-none focus:ring-1 focus:ring-teal-400"
          disabled={loading}
        />
        <button
          onClick={() => sendMessage(input)}
          disabled={!input.trim() || loading}
          className="px-4 py-2 bg-teal-600 text-white rounded-xl hover:bg-teal-700 disabled:opacity-50 transition-colors self-end"
        >
          ↑
        </button>
      </div>
      <p className="text-[10px] text-gray-400 mt-1 px-1">
        Actions are executed immediately unless dry run is enabled. Check Incidents / Maintenance tabs to see results.
      </p>
    </div>
  );
}
