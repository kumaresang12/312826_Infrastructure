import { useEffect, useState } from "react";
import api from "../../lib/api";
import HelpTooltip from "../shared/HelpTooltip";

interface NotificationDraft {
  id: string;
  type: string;
  subject: string;
  recipientEmail: string;
  status: string;
  createdAt: string;
}

export default function AdminOutbox() {
  const [drafts, setDrafts] = useState<NotificationDraft[]>([]);
  const [previewHtml, setPreviewHtml] = useState<string | null>(null);
  const [previewId, setPreviewId] = useState<string | null>(null);

  useEffect(() => {
    api.get<NotificationDraft[]>("/api/admin/notification-outbox").then(setDrafts).catch(() => {});
  }, []);

  const handlePreview = async (id: string) => {
    if (previewId === id) {
      setPreviewHtml(null);
      setPreviewId(null);
      return;
    }
    try {
      const html = await api.getText(`/api/admin/notification-outbox/${id}/html`);
      setPreviewHtml(html);
      setPreviewId(id);
    } catch {
      setPreviewHtml("<p>Failed to load preview</p>");
      setPreviewId(id);
    }
  };

  return (
    <div className="space-y-4">
      <div className="flex items-center gap-2">
        <h3 className="text-sm font-semibold text-navy">Notification Outbox ({drafts.length})</h3>
        <HelpTooltip text="Generated notification drafts ready for delivery. Each draft is an HTML email created when an event matches a subscriber's rules. Click Preview to inspect the content. In production, these would be sent via email." />
      </div>
      {drafts.length === 0 && (
        <p className="text-xs text-gray-400 py-4 text-center">No notification drafts generated yet.</p>
      )}
      <div className="space-y-2">
        {drafts.map((draft) => (
          <div key={draft.id} className="border border-gray-100 rounded-lg p-3">
            <div className="flex items-start justify-between">
              <div>
                <p className="text-xs font-medium text-navy">{draft.subject}</p>
                <p className="text-xs text-gray-500 mt-0.5">
                  {draft.type} · {draft.recipientEmail} · {draft.status}
                </p>
                <p className="text-xs text-gray-400">{new Date(draft.createdAt).toLocaleString()}</p>
              </div>
              <button
                onClick={() => handlePreview(draft.id)}
                className="text-xs px-2 py-1 rounded-md bg-teal-50 text-teal-700 border border-teal-200 hover:bg-teal-100 whitespace-nowrap"
              >
                {previewId === draft.id ? "Close" : "Preview"}
              </button>
            </div>
            {previewId === draft.id && previewHtml && (
              <div className="mt-3 border border-gray-200 rounded-md bg-white p-1 max-h-64 overflow-y-auto">
                <iframe
                  srcDoc={previewHtml}
                  title="Notification preview"
                  className="w-full h-48 border-0"
                  sandbox=""
                />
              </div>
            )}
          </div>
        ))}
      </div>
    </div>
  );
}
