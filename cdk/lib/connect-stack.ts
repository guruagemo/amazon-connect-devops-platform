import * as cdk from 'aws-cdk-lib';
import { Construct } from 'constructs';
import * as connect from 'aws-cdk-lib/aws-connect';

interface ConnectFlowStackProps extends cdk.StackProps {
  instanceArn: string;
  lambdaArn: string;
  salesQueueArn: string;
  supportQueueArn: string;
}

export class ConnectFlowStack extends cdk.Stack {
  constructor(scope: Construct, id: string, props: ConnectFlowStackProps) {
    super(scope, id, props);
    for (const [name, value] of Object.entries({
      instanceArn: props.instanceArn, lambdaArn: props.lambdaArn,
      salesQueueArn: props.salesQueueArn, supportQueueArn: props.supportQueueArn,
    })) {
      if (!value) throw new Error(`Missing required environment value: ${name}`);
    }

    const flow = {
      Version: '2019-10-30', StartAction: 'welcome', Metadata: {},
      Actions: [
        { Identifier: 'welcome', Type: 'MessageParticipant', Parameters: { Text: 'Thank you for calling our demonstration contact center.' }, Transitions: { NextAction: 'lookup', Errors: [{ NextAction: 'menu', ErrorType: 'NoMatchingError' }], Conditions: [] } },
        { Identifier: 'lookup', Type: 'InvokeLambdaFunction', Parameters: { LambdaFunctionARN: props.lambdaArn, InvocationTimeLimitSeconds: '3', InvocationType: 'SYNCHRONOUS', ResponseValidation: 'STRING_MAP' }, Transitions: { NextAction: 'menu', Errors: [{ NextAction: 'menu', ErrorType: 'NoMatchingError' }] } },
        { Identifier: 'menu', Type: 'GetParticipantInput', Parameters: { Text: 'For Sales, press 1. For Support, press 2.', InputTimeLimitSeconds: '5', StoreInput: 'False' }, Transitions: { NextAction: 'invalid', Conditions: [{ NextAction: 'sales-target', Condition: { Operator: 'Equals', Operands: ['1'] } }, { NextAction: 'support-target', Condition: { Operator: 'Equals', Operands: ['2'] } }], Errors: [{ NextAction: 'invalid', ErrorType: 'InputTimeLimitExceeded' }, { NextAction: 'invalid', ErrorType: 'NoMatchingCondition' }, { NextAction: 'invalid', ErrorType: 'NoMatchingError' }] } },
        { Identifier: 'sales-target', Type: 'UpdateContactTargetQueue', Parameters: { QueueId: props.salesQueueArn }, Transitions: { NextAction: 'sales-transfer', Errors: [{ NextAction: 'technical-error', ErrorType: 'NoMatchingError' }] } },
        { Identifier: 'sales-transfer', Type: 'TransferContactToQueue', Parameters: {}, Transitions: { NextAction: '', Errors: [{ NextAction: 'technical-error', ErrorType: 'QueueAtCapacity' }, { NextAction: 'technical-error', ErrorType: 'NoMatchingError' }] } },
        { Identifier: 'support-target', Type: 'UpdateContactTargetQueue', Parameters: { QueueId: props.supportQueueArn }, Transitions: { NextAction: 'support-transfer', Errors: [{ NextAction: 'technical-error', ErrorType: 'NoMatchingError' }] } },
        { Identifier: 'support-transfer', Type: 'TransferContactToQueue', Parameters: {}, Transitions: { NextAction: '', Errors: [{ NextAction: 'technical-error', ErrorType: 'QueueAtCapacity' }, { NextAction: 'technical-error', ErrorType: 'NoMatchingError' }] } },
        { Identifier: 'invalid', Type: 'MessageParticipant', Parameters: { Text: 'We did not receive a valid selection. Please call again.' }, Transitions: { NextAction: 'disconnect', Errors: [], Conditions: [] } },
        { Identifier: 'technical-error', Type: 'MessageParticipant', Parameters: { Text: 'We are unable to transfer your call at this time. Please try again later.' }, Transitions: { NextAction: 'disconnect', Errors: [], Conditions: [] } },
        { Identifier: 'disconnect', Type: 'DisconnectParticipant', Parameters: {}, Transitions: {} },
      ],
    };

    new connect.CfnContactFlow(this, 'PortfolioInboundIvr', {
      instanceArn: props.instanceArn,
      name: 'Portfolio-Inbound-IVR-CDK',
      type: 'CONTACT_FLOW',
      state: 'ACTIVE',
      content: JSON.stringify(flow),
      description: 'Portfolio DTMF IVR deployed with AWS CDK',
    });
  }
}
