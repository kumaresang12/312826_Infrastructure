import { Routes, Route, Navigate, useNavigate, useLocation } from "react-router-dom";
import { useState, useEffect, useCallback } from "react";
import { isAuthenticated, isAdmin, fetchIdentity, getDisplayName, getAuthSource, hasChecked } from "./lib/auth";
import SummaryPage from "./pages/SummaryPage";
import AdminPage from "./pages/AdminPage";
import NotificationPanel from "./components/status/NotificationPanel";
import api from "./lib/api";
import type { SummaryResponse } from "./lib/types";

function AppShell({ children }: { children: React.ReactNode }) {
  const navigate = useNavigate();
  const location = useLocation();
  const isHome = location.pathname === "/";

  const [showNotifications, setShowNotifications] = useState(false);
  const [unreadCount, setUnreadCount] = useState(0);
  const [summaryData, setSummaryData] = useState<SummaryResponse | null>(null);

  // Fetch unread count periodically and summary for notification panel
  useEffect(() => {
    if (!isAuthenticated()) return;
    const fetchCount = async () => {
      try {
        const res = await api.get<{ unread: number }>("/api/notifications/inbox/count");
        setUnreadCount(res.unread);
      } catch { /* ignore */ }
    };
    const fetchSummary = async () => {
      try {
        const res = await api.get<SummaryResponse>("/api/status/summary");
        setSummaryData(res);
      } catch { /* ignore */ }
    };
    fetchCount();
    fetchSummary();
    const interval = setInterval(fetchCount, 30000);
    return () => clearInterval(interval);
  }, []);

  return (
    <div className="min-h-screen" style={{ background: "#fcfcfc" }}>
      {/* Header — matches Reinvention.AI app header */}
      <header className="sticky top-0 z-[60] h-16 flex items-center justify-between px-8 border-b border-gray-100"
        style={{ background: "#fcfcfc" }}
      >
        <div className="flex items-center gap-3">
          <button onClick={() => navigate("/")} className="flex items-center" title="Home">
            <img src={`${import.meta.env.BASE_URL}images/re-ai-full-logo.svg`} alt="REINVENTION.AI" className="h-6 w-auto" />
          </button>
          <div className="h-5 w-px mx-3" style={{ background: "#dfe7e8" }} />
          <span className="text-[13px] font-medium" style={{ color: "#74777a" }}>
            Platform Status
          </span>
          {!isHome && (
            <>
              <div className="h-5 w-px mx-1" style={{ background: "#dfe7e8" }} />
              <button
                onClick={() => navigate("/")}
                className="flex items-center gap-1.5 text-[12px] font-medium transition-colors duration-200 px-2.5 py-1.5 rounded-md hover:bg-gray-100"
                style={{ color: "#46afb8" }}
                title="Back to dashboard"
              >
                <svg className="w-3.5 h-3.5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path strokeLinecap="round" strokeLinejoin="round" strokeWidth={2} d="M3 12l2-2m0 0l7-7 7 7M5 10v10a1 1 0 001 1h3m10-11l2 2m-2-2v10a1 1 0 01-1 1h-3m-6 0a1 1 0 001-1v-4a1 1 0 011-1h2a1 1 0 011 1v4a1 1 0 001 1m-6 0h6" />
                </svg>
                Dashboard
              </button>
            </>
          )}
        </div>
        <div className="flex items-center gap-4">
          {/* Notification bell */}
          <button
            onClick={() => setShowNotifications(!showNotifications)}
            className="relative p-1.5 rounded-md hover:bg-gray-100 transition-colors"
            title="Notifications"
            aria-label="Notifications"
          >
            <svg className="w-4.5 h-4.5" style={{ color: "#74777a" }} fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path strokeLinecap="round" strokeLinejoin="round" strokeWidth={1.8} d="M15 17h5l-1.405-1.405A2.032 2.032 0 0118 14.158V11a6.002 6.002 0 00-4-5.659V5a2 2 0 10-4 0v.341C7.67 6.165 6 8.388 6 11v3.159c0 .538-.214 1.055-.595 1.436L4 17h5m6 0v1a3 3 0 11-6 0v-1m6 0H9" />
            </svg>
            {unreadCount > 0 && (
              <span className="absolute -top-0.5 -right-0.5 bg-red-500 text-white text-[9px] font-bold min-w-[16px] h-4 flex items-center justify-center rounded-full px-1">
                {unreadCount > 99 ? "99+" : unreadCount}
              </span>
            )}
          </button>

          {isAdmin() && (
            <button
              onClick={() => navigate("/admin")}
              className="btn-secondary text-[12px] py-1.5 px-3"
            >
              Admin Panel
            </button>
          )}
          <span className="badge bg-[rgba(70,175,184,0.1)] text-brand-teal">
            {getDisplayName() || "Authenticated"}
          </span>
          {isAdmin() ? (
            <span className="badge bg-[#eff6ff] text-[#1d4ed8] text-[10px]">
              Admin
            </span>
          ) : (
            <span className="badge bg-[#f9fafb] text-[#6b7280] text-[10px]">
              Viewer
            </span>
          )}
          {getAuthSource() === "oidc" && (
            <span className="badge bg-[#f0fdf4] text-[#166534] text-[10px]">
              SSO
            </span>
          )}
        </div>
      </header>

      {/* Notification panel */}
      {showNotifications && summaryData && (
        <NotificationPanel
          tiers={summaryData.tiers}
          environments={summaryData.environments}
          onClose={() => setShowNotifications(false)}
          onUnreadChange={setUnreadCount}
        />
      )}

      {/* Main content area */}
      <main className="max-w-[1200px] mx-auto px-8 py-6">
        {children}
      </main>

      {/* Footer */}
      <footer className="text-center py-4">
        <p className="text-[11px]" style={{ color: "#9ca3af" }}>
          © 2026 Accenture. All rights reserved.
        </p>
      </footer>
    </div>
  );
}

function ProtectedRoute({ children }: { children: React.ReactNode }) {
  if (!isAuthenticated()) {
    return (
      <div className="min-h-screen flex items-center justify-center px-4" style={{ background: "#fcfcfc" }}>
        <div className="max-w-[420px] text-center">
          <img src={`${import.meta.env.BASE_URL}images/re-ai-full-logo.svg`} alt="REINVENTION.AI" className="h-6 w-auto mx-auto mb-8" />
          <h2 className="font-light mb-3" style={{ fontSize: "24px", color: "#1e163c" }}>
            Authentication required
          </h2>
          <p className="text-[13px] leading-relaxed" style={{ color: "#74777a" }}>
            You are not authenticated through Accenture SSO. Please access this
            application through the SRE Utilities URL:
          </p>
          <p className="text-[13px] font-medium mt-3" style={{ color: "#46afb8" }}>
            https://sre-utilities.riai-le.accenture.com/healthstatus/
          </p>
        </div>
      </div>
    );
  }
  return <AppShell>{children}</AppShell>;
}

export default function App() {
  const location = useLocation();
  const [, setTick] = useState(0);
  const [identityChecked, setIdentityChecked] = useState(hasChecked());
  const forceUpdate = useCallback(() => setTick((t) => t + 1), []);

  // Fetch SSO identity on first load
  useEffect(() => {
    if (hasChecked()) return;
    fetchIdentity().then(() => {
      setIdentityChecked(true);
      forceUpdate();
    });
  }, [forceUpdate]);

  // Re-render when location changes
  useEffect(() => {
    forceUpdate();
  }, [location, forceUpdate]);

  // Re-check on window focus
  useEffect(() => {
    const handler = () => forceUpdate();
    window.addEventListener("focus", handler);
    return () => window.removeEventListener("focus", handler);
  }, [forceUpdate]);

  // Show loading spinner until identity check completes
  if (!identityChecked) {
    return (
      <div className="min-h-screen flex items-center justify-center" style={{ background: "#fcfcfc" }}>
        <p className="text-[13px]" style={{ color: "#74777a" }}>Authenticating via Accenture SSO...</p>
      </div>
    );
  }

  return (
    <Routes>
      <Route
        path="/"
        element={
          <ProtectedRoute>
            <SummaryPage />
          </ProtectedRoute>
        }
      />
      <Route
        path="/admin"
        element={
          <ProtectedRoute>
            {isAdmin() ? <AdminPage /> : <Navigate to="/" replace />}
          </ProtectedRoute>
        }
      />
      <Route path="*" element={<Navigate to="/" replace />} />
    </Routes>
  );
}
