#!/usr/bin/env node
import * as cdk from 'aws-cdk-lib';
import { ConnectFlowStack } from '../lib/connect-stack';

const app = new cdk.App();
new ConnectFlowStack(app, 'ConnectFlowStack', {
  env: { account: process.env.CDK_DEFAULT_ACCOUNT, region: process.env.CDK_DEFAULT_REGION },
  instanceArn: process.env.CONNECT_INSTANCE_ARN ?? '',
  lambdaArn: process.env.LAMBDA_ARN ?? '',
  salesQueueArn: process.env.SALES_QUEUE_ARN ?? '',
  supportQueueArn: process.env.SUPPORT_QUEUE_ARN ?? '',
});
