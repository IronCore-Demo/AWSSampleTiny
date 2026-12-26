import { useEffect, useState } from 'react';

interface KmsKeyInfo {
  region: string;
  keyId?: string;
  arn?: string;
  keySpec?: string;
  keyUsage?: string;
  keyState?: string;
  pqcStatus?: string;
  error?: string;
}

interface StoredEvent {
  key: string;
  size: number;
  lastModified: string;
}

interface StatusPayload {
  project: string;
  environment: string;
  timestamp: string;
  regions: { primary: string; secondary: string };
  compute: {
    ec2Host: { region: string; instanceId: string; instanceType: string; management: string };
    lambda: { region: string; runtime: string; opensslVersion: string };
  };
  storage: { region: string; bucket: string; recentEvents: StoredEvent[] };
  messageBus: {
    region: string;
    eventBusName: string;
    sqsQueueUrl: string;
    queueAttributes?: Record<string, string>;
  };
  kmsPairA: { symmetricKey: KmsKeyInfo; asymmetricKey: KmsKeyInfo };
}

export default function App() {
  const [status, setStatus] = useState<StatusPayload | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [publishing, setPublishing] = useState(false);
  const [eventLog, setEventLog] = useState<string[]>([]);

  const fetchStatus = async () => {
    try {
      setError(null);
      const res = await fetch('/api/status');
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const data: StatusPayload = await res.json();
      setStatus(data);
    } catch (err) {
      setError(
        err instanceof Error
          ? `Live API unavailable (${err.message}). Deploy via ./deploy.ps1 to connect CloudFront -> API Gateway -> Lambda.`
          : 'Live API unavailable'
      );
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    fetchStatus();
  }, []);

  const handlePublishEvent = async () => {
    setPublishing(true);
    try {
      const res = await fetch('/api/events', {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({
          message: 'Manual ForceGuard Tiny EventBridge test from CloudFront dashboard',
          triggeredBy: 'web-dashboard',
        }),
      });
      const data = await res.json();
      const ts = new Date().toLocaleTimeString();
      setEventLog((prev) => [
        `[${ts}] Published EventBridge event ${data.eventBridgeId || 'ok'} -> ${data.eventBus} (${data.region})`,
        ...prev.slice(0, 7),
      ]);
      // Give EventBridge -> SQS -> Lambda -> S3 ~2s then refresh stored artifacts
      setTimeout(() => {
        fetchStatus();
      }, 2200);
    } catch (err) {
      const ts = new Date().toLocaleTimeString();
      setEventLog((prev) => [
        `[${ts}] Publish failed: ${err instanceof Error ? err.message : 'unknown error'}`,
        ...prev.slice(0, 7),
      ]);
    } finally {
      setPublishing(false);
    }
  };

  return (
    <div className="dashboard-container">
      <header className="dashboard-header">
        <div className="header-brand">
          <div className="brand-icon">FG</div>
          <div>
            <h1 className="brand-title">ForceGuard Tiny — AWS PQC Demo</h1>
            <p className="brand-sub">
              2-Region Low-Cost Stack • S3 + EC2/Lambda + EventBridge/SQS + CloudFront + KMS Pair A
            </p>
          </div>
        </div>

        <div className="status-bar">
          <span className="badge badge-region">
            {status ? `${status.regions.primary} + ${status.regions.secondary}` : 'us-east-1 + us-west-2'}
          </span>
          <span className="badge badge-online">
            <span className="pulse-dot"></span>
            ~$14.22/mo (~$2.98 sleep)
          </span>
        </div>
      </header>

      {error && (
        <div className="panel" style={{ borderColor: 'rgba(251, 191, 36, 0.4)' }}>
          <p className="mono" style={{ color: '#fbbf24' }}>{error}</p>
        </div>
      )}

      <section className="stats-grid">
        <div className="stat-card">
          <div className="stat-label">
            <span>Host Compute (us-east-1)</span>
            <span className="mono">SSM</span>
          </div>
          <div className="stat-value">t3.micro</div>
          <div className="stat-sub mono">
            {status?.compute.ec2Host.instanceId || 'Ubuntu 22.04 • Nginx TLS 1.2 RSA-2048'}
          </div>
        </div>

        <div className="stat-card">
          <div className="stat-label">
            <span>Serverless Compute (us-west-2)</span>
            <span className="mono">Lambda</span>
          </div>
          <div className="stat-value">{status?.compute.lambda.runtime || 'Node 20'}</div>
          <div className="stat-sub mono">
            OpenSSL {status?.compute.lambda.opensslVersion || '3.0.x'}
          </div>
        </div>

        <div className="stat-card">
          <div className="stat-label">
            <span>Message Bus (us-west-2)</span>
            <span className="mono">$0/mo</span>
          </div>
          <div className="stat-value">EventBridge</div>
          <div className="stat-sub mono">
            {status?.messageBus.eventBusName || 'forceguard-tiny-dev-event-bus'} → SQS
          </div>
        </div>

        <div className="stat-card">
          <div className="stat-label">
            <span>KMS Pair A (2 Regions)</span>
            <span className="mono">$2/mo</span>
          </div>
          <div className="stat-value">
            {status?.kmsPairA.asymmetricKey.keySpec || 'RSA_2048'}
          </div>
          <div className="stat-sub" style={{ color: '#fbbf24' }}>
            {status?.kmsPairA.asymmetricKey.pqcStatus || 'Target: ML_KEM_768 PQC Upgrade'}
          </div>
        </div>
      </section>

      <div className="content-grid">
        <div>
          <section className="panel">
            <div className="panel-header">
              <h2 className="panel-title">ForceGuard PQC Upgrade Targets</h2>
              <button className="btn btn-secondary" onClick={fetchStatus} disabled={loading}>
                {loading ? 'Refreshing...' : 'Refresh Live Posture'}
              </button>
            </div>
            <table className="device-table">
              <thead>
                <tr>
                  <th>Layer</th>
                  <th>Region</th>
                  <th>Resource</th>
                  <th>Current Posture</th>
                </tr>
              </thead>
              <tbody>
                <tr>
                  <td>Host Compute</td>
                  <td className="mono">{status?.regions.primary || 'us-east-1'}</td>
                  <td className="mono">{status?.compute.ec2Host.instanceId || 't3.micro (SSM)'}</td>
                  <td>Ubuntu 22.04 • Nginx HTTP:80 + TLS 1.2 RSA-2048</td>
                </tr>
                <tr>
                  <td>KMS Key #2 (Asymmetric)</td>
                  <td className="mono">{status?.kmsPairA.asymmetricKey.region || 'us-east-1'}</td>
                  <td className="mono">{status?.kmsPairA.asymmetricKey.keySpec || 'RSA_2048'}</td>
                  <td style={{ color: '#fbbf24' }}>
                    {status?.kmsPairA.asymmetricKey.pqcStatus || 'Upgrade -> ML_KEM_768'}
                  </td>
                </tr>
                <tr>
                  <td>KMS Key #1 (Symmetric)</td>
                  <td className="mono">{status?.kmsPairA.symmetricKey.region || 'us-west-2'}</td>
                  <td className="mono">{status?.kmsPairA.symmetricKey.keySpec || 'SYMMETRIC_DEFAULT'}</td>
                  <td style={{ color: '#34d399' }}>
                    {status?.kmsPairA.symmetricKey.pqcStatus || 'AES-256 (Grover-Resistant)'}
                  </td>
                </tr>
                <tr>
                  <td>Storage (S3)</td>
                  <td className="mono">{status?.storage.region || 'us-west-2'}</td>
                  <td className="mono">{status?.storage.bucket || 'forceguard-tiny-dev-storage'}</td>
                  <td>KMS Key #1 • Audit aws:SecureTransport Policy</td>
                </tr>
                <tr>
                  <td>Message Bus</td>
                  <td className="mono">{status?.messageBus.region || 'us-west-2'}</td>
                  <td className="mono">{status?.messageBus.eventBusName || 'event-bus -> sqs'}</td>
                  <td>EventBridge Custom Bus → KMS-Encrypted SQS + DLQ</td>
                </tr>
                <tr>
                  <td>Edge Service</td>
                  <td className="mono">Global</td>
                  <td className="mono">CloudFront + HTTP API</td>
                  <td>Default TLS Policy → Upgrade to TLS 1.3 PQC</td>
                </tr>
              </tbody>
            </table>
          </section>

          <section className="panel">
            <div className="panel-header">
              <h2 className="panel-title">Persisted Event Artifacts in S3 (/artifacts/events/)</h2>
              <span className="mono" style={{ color: '#94a3b8' }}>
                {status?.storage.recentEvents.length || 0} recent
              </span>
            </div>
            <div className="connection-feed">
              {status?.storage.recentEvents.length ? (
                status.storage.recentEvents.map((ev) => (
                  <div className="feed-item" key={ev.key}>
                    <span>{ev.key}</span>
                    <span style={{ color: '#94a3b8' }}>
                      {ev.size} B • {new Date(ev.lastModified).toLocaleTimeString()}
                    </span>
                  </div>
                ))
              ) : (
                <div className="feed-item">
                  <span>No events stored yet. Click "Publish Test Event" to exercise the bus.</span>
                </div>
              )}
            </div>
          </section>
        </div>

        <div>
          <section className="panel">
            <div className="panel-header">
              <h2 className="panel-title">Live End-to-End Pipeline Test</h2>
            </div>
            <p className="brand-sub" style={{ marginBottom: '16px', lineHeight: 1.5 }}>
              Triggers <strong>CloudFront → API Gateway → Lambda → EventBridge → SQS → Lambda → S3 (KMS)</strong> across the secondary region.
            </p>
            <button
              className="btn"
              style={{ width: '100%', marginBottom: '16px' }}
              onClick={handlePublishEvent}
              disabled={publishing}
            >
              {publishing ? 'Publishing to EventBridge...' : 'Publish Test Event'}
            </button>
            <div className="connection-feed">
              {eventLog.length ? (
                eventLog.map((line, idx) => (
                  <div className="feed-item" key={idx}>
                    <span>{line}</span>
                  </div>
                ))
              ) : (
                <div className="feed-item">
                  <span>Ready to publish test events to EventBridge.</span>
                </div>
              )}
            </div>
          </section>
        </div>
      </div>
    </div>
  );
}
