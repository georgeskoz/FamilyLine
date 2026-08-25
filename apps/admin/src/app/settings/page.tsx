'use client';

import { useEffect, useState } from 'react';
import { doc, onSnapshot, setDoc } from 'firebase/firestore';
import {
  getDb,
  AppConfig,
  DEFAULT_NOTIFICATION_TEMPLATES,
  MAX_MOMENT_DURATION_SECONDS,
} from '@familyline/shared';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { logAdminAction } from '@/lib/adminLog';
import { useAdminUser } from '@/hooks/useAdminUser';
import { useToast } from '@/components/providers/ToastProvider';
import { CardSkeletonGrid } from '@/components/admin/Skeletons';

const CONFIG_DOC_ID = 'global';

export default function SettingsPage() {
  const { adminUid, adminName } = useAdminUser();
  const { toast } = useToast();
  const [config, setConfig] = useState<AppConfig>({
    id: CONFIG_DOC_ID,
    notificationTemplates: DEFAULT_NOTIFICATION_TEMPLATES,
    maxMomentDuration: MAX_MOMENT_DURATION_SECONDS,
    maintenanceMode: false,
    minorAgeThreshold: 18,
    defaultInviteExpiryDays: 7,
  });
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    return onSnapshot(doc(getDb(), 'appConfig', CONFIG_DOC_ID), (snap) => {
      if (snap.exists()) {
        const data = snap.data();
        setConfig({
          id: CONFIG_DOC_ID,
          notificationTemplates: {
            ...DEFAULT_NOTIFICATION_TEMPLATES,
            ...(data.notificationTemplates as AppConfig['notificationTemplates']),
          },
          maxMomentDuration: Number(data.maxMomentDuration ?? MAX_MOMENT_DURATION_SECONDS),
          maintenanceMode: Boolean(data.maintenanceMode),
          minorAgeThreshold: Number(data.minorAgeThreshold ?? 18),
          defaultInviteExpiryDays: Number(data.defaultInviteExpiryDays ?? 7),
        });
      }
      setLoading(false);
    });
  }, []);

  const handleSave = async () => {
    setSaving(true);
    try {
      await setDoc(doc(getDb(), 'appConfig', CONFIG_DOC_ID), {
        notificationTemplates: config.notificationTemplates,
        maxMomentDuration: config.maxMomentDuration,
        maintenanceMode: config.maintenanceMode,
        minorAgeThreshold: config.minorAgeThreshold ?? 18,
        defaultInviteExpiryDays: config.defaultInviteExpiryDays ?? 7,
      });
      await logAdminAction(adminUid, adminName, 'update_config', CONFIG_DOC_ID, 'appConfig', 'Updated global app configuration');
      toast('Settings saved successfully');
    } catch {
      toast('Failed to save settings', 'error');
    } finally {
      setSaving(false);
    }
  };

  const updateTemplate = (key: keyof AppConfig['notificationTemplates'], value: string) => {
    setConfig((prev) => ({
      ...prev,
      notificationTemplates: { ...prev.notificationTemplates, [key]: value },
    }));
  };

  if (loading) {
    return (
      <AdminGuard>
        <AdminShell title="Settings">
          <CardSkeletonGrid count={2} />
        </AdminShell>
      </AdminGuard>
    );
  }

  return (
    <AdminGuard>
      <AdminShell title="Settings">
        <div className="max-w-2xl space-y-6">
          <Card className="shadow-sm">
            <CardHeader>
              <CardTitle>Platform Settings</CardTitle>
              <CardDescription>Global configuration stored in Firestore</CardDescription>
            </CardHeader>
            <CardContent className="space-y-4">
              <div>
                <label className="mb-1 block text-sm font-medium">Minor Age Threshold</label>
                <Input
                  type="number"
                  value={config.minorAgeThreshold ?? 18}
                  onChange={(e) =>
                    setConfig((prev) => ({
                      ...prev,
                      minorAgeThreshold: parseInt(e.target.value, 10) || 18,
                    }))
                  }
                  min={13}
                  max={21}
                />
              </div>
              <div>
                <label className="mb-1 block text-sm font-medium">Default Invite Expiry (days)</label>
                <Input
                  type="number"
                  value={config.defaultInviteExpiryDays ?? 7}
                  onChange={(e) =>
                    setConfig((prev) => ({
                      ...prev,
                      defaultInviteExpiryDays: parseInt(e.target.value, 10) || 7,
                    }))
                  }
                  min={1}
                  max={90}
                />
              </div>
              <div>
                <label className="mb-1 block text-sm font-medium">Max Moment Duration (seconds)</label>
                <Input
                  type="number"
                  value={config.maxMomentDuration}
                  onChange={(e) =>
                    setConfig((prev) => ({
                      ...prev,
                      maxMomentDuration: parseInt(e.target.value, 10) || 30,
                    }))
                  }
                  min={5}
                  max={120}
                />
              </div>
              <div className="flex items-center justify-between">
                <div>
                  <p className="text-sm font-medium">Maintenance Mode</p>
                  <p className="text-sm text-muted-foreground">Temporarily disable consumer access</p>
                </div>
                <button
                  type="button"
                  onClick={() =>
                    setConfig((prev) => ({ ...prev, maintenanceMode: !prev.maintenanceMode }))
                  }
                  className={`relative h-7 w-12 rounded-full transition-colors ${
                    config.maintenanceMode ? 'bg-red-500' : 'bg-gray-200'
                  }`}
                >
                  <span
                    className={`absolute top-0.5 h-6 w-6 rounded-full bg-white shadow transition-transform ${
                      config.maintenanceMode ? 'left-5' : 'left-0.5'
                    }`}
                  />
                </button>
              </div>
            </CardContent>
          </Card>

          <Card className="shadow-sm">
            <CardHeader>
              <CardTitle>Notification Templates</CardTitle>
              <CardDescription>
                Use placeholders like {'{groupName}'}, {'{callerName}'}, {'{inviteCode}'}
              </CardDescription>
            </CardHeader>
            <CardContent className="space-y-4">
              <div>
                <label className="mb-1 block text-sm font-medium">Welcome Email</label>
                <textarea
                  value={config.notificationTemplates.welcomeEmail ?? ''}
                  onChange={(e) => updateTemplate('welcomeEmail', e.target.value)}
                  className="w-full rounded-md border border-input px-3 py-2 text-sm"
                  rows={3}
                />
              </div>
              <div>
                <label className="mb-1 block text-sm font-medium">Invite Email</label>
                <textarea
                  value={config.notificationTemplates.inviteEmail ?? ''}
                  onChange={(e) => updateTemplate('inviteEmail', e.target.value)}
                  className="w-full rounded-md border border-input px-3 py-2 text-sm"
                  rows={3}
                />
              </div>
              {(['invite', 'call', 'moment', 'connectRequest', 'doorbell'] as const).map((key) => (
                <div key={key}>
                  <label className="mb-1 block text-sm font-medium capitalize">{key}</label>
                  <Input
                    value={config.notificationTemplates[key] ?? ''}
                    onChange={(e) => updateTemplate(key, e.target.value)}
                  />
                </div>
              ))}
            </CardContent>
          </Card>

          <Button onClick={handleSave} disabled={saving}>
            {saving ? 'Saving...' : 'Save Configuration'}
          </Button>
        </div>
      </AdminShell>
    </AdminGuard>
  );
}
