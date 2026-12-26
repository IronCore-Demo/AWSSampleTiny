import crypto from 'node:crypto';
import { S3Client, PutObjectCommand, ListObjectsV2Command } from '@aws-sdk/client-s3';
import { EventBridgeClient, PutEventsCommand } from '@aws-sdk/client-eventbridge';
import { KMSClient, DescribeKeyCommand } from '@aws-sdk/client-kms';
import { SQSClient, GetQueueAttributesCommand } from '@aws-sdk/client-sqs';

const PRIMARY_REGION = process.env.PRIMARY_REGION || 'us-east-1';
const SECONDARY_REGION = process.env.SECONDARY_REGION || 'us-west-2';
const STORAGE_BUCKET = process.env.STORAGE_BUCKET || '';
const EVENT_BUS_NAME = process.env.EVENT_BUS_NAME || '';
const SQS_QUEUE_URL = process.env.SQS_QUEUE_URL || '';
const SYMMETRIC_KMS_ARN = process.env.SYMMETRIC_KMS_ARN || '';
const RSA_KMS_ARN = process.env.RSA_KMS_ARN || '';
const EC2_INSTANCE_ID = process.env.EC2_INSTANCE_ID || '';

const s3 = new S3Client({ region: SECONDARY_REGION });
const eb = new EventBridgeClient({ region: SECONDARY_REGION });
const sqs = new SQSClient({ region: SECONDARY_REGION });
const kmsSecondary = new KMSClient({ region: SECONDARY_REGION });
const kmsPrimary = new KMSClient({ region: PRIMARY_REGION });

function jsonResponse(statusCode, body) {
  return {
    statusCode,
    headers: {
      'content-type': 'application/json',
      'cache-control': 'no-store',
    },
    body: JSON.stringify(body),
  };
}

async function handleSqsRecords(records) {
  const results = [];
  for (const record of records) {
    let payload;
    try {
      payload = JSON.parse(record.body);
    } catch {
      payload = { raw: record.body };
    }

    const eventId = payload.id || record.messageId || crypto.randomUUID();
    const key = `artifacts/events/${new Date().toISOString().replace(/[:.]/g, '-')}-${eventId}.json`;

    const storedRecord = {
      eventId,
      processedAt: new Date().toISOString(),
      processorRegion: SECONDARY_REGION,
      nodeVersion: process.version,
      opensslVersion: process.versions.openssl,
      source: payload.source || 'forceguard.tiny.app',
      detailType: payload['detail-type'] || 'DemoEvent',
      detail: payload.detail || payload,
    };

    await s3.send(
      new PutObjectCommand({
        Bucket: STORAGE_BUCKET,
        Key: key,
        Body: JSON.stringify(storedRecord, null, 2),
        ContentType: 'application/json',
        ServerSideEncryption: 'aws:kms',
        SSEKMSKeyId: SYMMETRIC_KMS_ARN,
      })
    );

    results.push({ eventId, s3Key: key });
  }
  return { processed: results.length, results };
}

async function describeKeySafe(client, keyId, region) {
  if (!keyId) return { region, error: 'Not configured' };
  try {
    const res = await client.send(new DescribeKeyCommand({ KeyId: keyId }));
    const m = res.KeyMetadata || {};
    return {
      region,
      keyId: m.KeyId,
      arn: m.Arn,
      keySpec: m.KeySpec,
      keyUsage: m.KeyUsage,
      keyState: m.KeyState,
      pqcStatus:
        m.KeySpec === 'SYMMETRIC_DEFAULT'
          ? 'AES-256 (Grover-Resistant)'
          : m.KeySpec && m.KeySpec.startsWith('ML_')
            ? 'Post-Quantum Ready'
            : 'Classical — ForceGuard Upgrade Target',
    };
  } catch (err) {
    return { region, arn: keyId, error: err.message };
  }
}

async function handleStatus() {
  const [symKey, rsaKey, sqsAttrs, s3List] = await Promise.all([
    describeKeySafe(kmsSecondary, SYMMETRIC_KMS_ARN, SECONDARY_REGION),
    describeKeySafe(kmsPrimary, RSA_KMS_ARN, PRIMARY_REGION),
    SQS_QUEUE_URL
      ? sqs
          .send(
            new GetQueueAttributesCommand({
              QueueUrl: SQS_QUEUE_URL,
              AttributeNames: [
                'ApproximateNumberOfMessages',
                'ApproximateNumberOfMessagesNotVisible',
                'KmsMasterKeyId',
              ],
            })
          )
          .then((r) => r.Attributes || {})
          .catch((e) => ({ error: e.message }))
      : Promise.resolve({}),
    STORAGE_BUCKET
      ? s3
          .send(
            new ListObjectsV2Command({
              Bucket: STORAGE_BUCKET,
              Prefix: 'artifacts/events/',
              MaxKeys: 20,
            })
          )
          .then((r) =>
            (r.Contents || [])
              .sort((a, b) => new Date(b.LastModified) - new Date(a.LastModified))
              .slice(0, 10)
              .map((obj) => ({
                key: obj.Key,
                size: obj.Size,
                lastModified: obj.LastModified,
              }))
          )
          .catch(() => [])
      : Promise.resolve([]),
  ]);

  return jsonResponse(200, {
    project: process.env.PROJECT_NAME || 'forceguard-tiny',
    environment: process.env.ENVIRONMENT || 'dev',
    timestamp: new Date().toISOString(),
    regions: {
      primary: PRIMARY_REGION,
      secondary: SECONDARY_REGION,
    },
    compute: {
      ec2Host: {
        region: PRIMARY_REGION,
        instanceId: EC2_INSTANCE_ID,
        instanceType: 't3.micro',
        management: 'AWS SSM (Zero Public SSH)',
      },
      lambda: {
        region: SECONDARY_REGION,
        runtime: process.version,
        opensslVersion: process.versions.openssl,
      },
    },
    storage: {
      region: SECONDARY_REGION,
      bucket: STORAGE_BUCKET,
      recentEvents: s3List,
    },
    messageBus: {
      region: SECONDARY_REGION,
      eventBusName: EVENT_BUS_NAME,
      sqsQueueUrl: SQS_QUEUE_URL,
      queueAttributes: sqsAttrs,
    },
    kmsPairA: {
      symmetricKey: symKey,
      asymmetricKey: rsaKey,
    },
  });
}

async function handlePublishEvent(event) {
  let body = {};
  try {
    body = event.body ? JSON.parse(event.body) : {};
  } catch {
    body = {};
  }

  const eventId = crypto.randomUUID();
  const detail = {
    eventId,
    message: body.message || 'ForceGuard Tiny end-to-end EventBridge -> SQS -> Lambda -> S3 test',
    triggeredBy: body.triggeredBy || 'dashboard',
    timestamp: new Date().toISOString(),
  };

  const res = await eb.send(
    new PutEventsCommand({
      Entries: [
        {
          EventBusName: EVENT_BUS_NAME,
          Source: 'forceguard.tiny.app',
          DetailType: 'ForceGuardDemoEvent',
          Detail: JSON.stringify(detail),
        },
      ],
    })
  );

  return jsonResponse(202, {
    accepted: true,
    eventBus: EVENT_BUS_NAME,
    region: SECONDARY_REGION,
    failedEntryCount: res.FailedEntryCount || 0,
    eventBridgeId: res.Entries?.[0]?.EventId || null,
    detail,
  });
}

export const handler = async (event) => {
  // 1. SQS Event Source Mapping (EventBridge -> SQS -> Lambda -> S3)
  if (Array.isArray(event?.Records) && event.Records[0]?.eventSource === 'aws:sqs') {
    return handleSqsRecords(event.Records);
  }

  // 2. API Gateway v2 HTTP API routes
  const method = event?.requestContext?.http?.method || 'GET';
  const path = event?.rawPath || event?.requestContext?.http?.path || '/';

  if (method === 'GET' && path.endsWith('/health')) {
    return jsonResponse(200, {
      status: 'ok',
      project: process.env.PROJECT_NAME || 'forceguard-tiny',
      primaryRegion: PRIMARY_REGION,
      secondaryRegion: SECONDARY_REGION,
      nodeVersion: process.version,
      opensslVersion: process.versions.openssl,
      timestamp: new Date().toISOString(),
    });
  }

  if (method === 'GET' && path.endsWith('/status')) {
    return handleStatus();
  }

  if (method === 'POST' && path.endsWith('/events')) {
    return handlePublishEvent(event);
  }

  return jsonResponse(404, { error: 'Not Found', method, path });
};
