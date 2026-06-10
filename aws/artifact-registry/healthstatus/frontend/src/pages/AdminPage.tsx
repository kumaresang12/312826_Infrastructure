import { useState } from "react";
import { useNavigate } from "react-router-dom";
import AdminIncidents from "../components/admin/AdminIncidents";
import AdminMaintenance from "../components/admin/AdminMaintenance";
import AdminAlertRules from "../components/admin/AdminAlertRules";
import AdminSubscriptions from "../components/admin/AdminSubscriptions";
import AdminOutbox from "../components/admin/AdminOutbox";
import AdminAuditLog from "../components/admin/AdminAuditLog";
import AdminPollerConfig from "../components/admin/AdminPollerConfig";
import AdminSimulator from "../components/admin/AdminSimulator";
import AdminChat from "../components/admin/AdminChat";

const TABS = ["Chat", "Incidents", "Maintenance", "Alert Rules", "Subscriptions", "Outbox", "Poller", "Simulator", "Audit Log"] as const;
type Tab = typeof TABS[number];

export default function AdminPage() {
  const [activeTab, setActiveTab] = useState<Tab>("Chat");
  const navigate = useNavigate();

  return (
    <div>
      <div className="flex items-center justify-between mb-6">
        <div className="flex items-center gap-4">
          <button
            onClick={() => navigate("/")}
            className="btn-secondary text-[12px] py-1.5 px-3"
          >
            ← Display View
          </button>
          <h2 className="text-lg font-semibold text-navy">Admin Panel</h2>
        </div>
      </div>

      {/* Tabs */}
      <div className="flex gap-1 mb-6 overflow-x-auto pb-px">
        {TABS.map((tab) => (
          <button
            key={tab}
            onClick={() => setActiveTab(tab)}
            className={`px-4 py-2 text-xs font-medium rounded-lg whitespace-nowrap transition-colors ${
              activeTab === tab
                ? "bg-teal-50 text-teal-700 border border-teal-200"
                : "text-gray-500 hover:text-gray-700 hover:bg-gray-50"
            }`}
          >
            {tab}
          </button>
        ))}
      </div>

      {/* Tab content */}
      <div className="bg-white rounded-xl border border-gray-100 p-5">
        {activeTab === "Chat" && <AdminChat />}
        {activeTab === "Incidents" && <AdminIncidents />}
        {activeTab === "Maintenance" && <AdminMaintenance />}
        {activeTab === "Alert Rules" && <AdminAlertRules />}
        {activeTab === "Subscriptions" && <AdminSubscriptions />}
        {activeTab === "Outbox" && <AdminOutbox />}
        {activeTab === "Poller" && <AdminPollerConfig />}
        {activeTab === "Simulator" && <AdminSimulator />}
        {activeTab === "Audit Log" && <AdminAuditLog />}
      </div>
    </div>
  );
}
