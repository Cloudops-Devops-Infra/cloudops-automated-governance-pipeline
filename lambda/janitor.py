import os
import json
import uuid
import datetime
import boto3

def lambda_handler(event, context):
    s3 = boto3.client('s3')
    sns = boto3.client('sns')
    dynamodb = boto3.resource('dynamodb')
    
    sns_topic_arn = os.environ.get('SNS_TOPIC_ARN')
    table_name = os.environ.get('LEDGER_TABLE')
    bucket_name = "dev-unoptimized-raw-data-bucket"
    
    try:
        versioning = s3.get_bucket_versioning(Bucket=bucket_name)
        status = versioning.get('Status', 'Disabled')
        
        if status != 'Enabled':
            s3.put_bucket_versioning(
                Bucket=bucket_name,
                VersioningConfiguration={'Status': 'Enabled'}
            )
            
            # V2 UPDATE: Enhanced alerting message
            report_message = f" [V2-CANARY] AUTO-REMEDIATION EXECUTED!\n" \
                             f"Resource: {bucket_name}\n" \
                             f"Status: Restored to compliant state automatically."
            
            if table_name:
                table = dynamodb.Table(table_name)
                table.put_item(
                    Item={
                        'RemediationId': str(uuid.uuid4()),
                        'Timestamp': str(datetime.datetime.utcnow()),
                        'ResourceTarget': bucket_name,
                        'ResourceType': 'S3Bucket',
                        'Violation': f"Versioning was: {status}",
                        'Status': 'RemediatedSuccessfully',
                        'EngineVersion': 'V2-Canary' # New field tracking our canary release!
                    }
                )
        else:
            report_message = f" [V2-CANARY] Compliance Report: {bucket_name} is compliant."
                             
    except Exception as e:
        report_message = f" CRITICAL: V2 Engine failed!\nError: {str(e)}"

    if sns_topic_arn:
        sns.publish(
            TopicArn=sns_topic_arn,
            Subject="CloudOps Governance Ledger Alert",
            Message=report_message
        )
        
    return {
        'statusCode': 200,
        'body': json.dumps('V2 Evaluation complete.')
    }
