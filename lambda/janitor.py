import os
import boto3
import uuid
from datetime import datetime

def lambda_handler(event, context):
    # Automatically drops endpoint_url in production so it routes to real AWS
    endpoint_url = os.environ.get("AWS_ENDPOINT_URL") or None
    
    s3 = boto3.client('s3', endpoint_url=endpoint_url)
    dynamodb = boto3.resource('dynamodb', endpoint_url=endpoint_url)
    
    ledger_table = os.environ.get("LEDGER_TABLE", "enterprise-compliance-remediation-history-live-v1")
    table = dynamodb.Table(ledger_table)
    
    print("Received event: ", event)
    
    # Handle console test events smoothly to verify connection instantly
    if "Records" not in event:
        table.put_item(
            Item={
                'RemediationId': str(uuid.uuid4()),
                'Timestamp': str(datetime.utcnow()),
                'ResourceTarget': 'manual-console-test',
                'ResourceType': 'DiagnosticTest',
                'Violation': 'None (Manual Test Trigger)',
                'Status': 'Success: Table Connection Confirmed',
                'EngineVersion': 'V3-Final-Prod'
            }
        )
        return {"statusCode": 200, "body": "Manual diagnostic test successful!"}

    # Core Event Remediator Processing
    for record in event.get('Records', []):
        bucket_name = record['s3']['bucket']['name']
        object_key = record['s3']['object']['key']
        
        # Pull ACL layout properties
        try:
            acl = s3.get_object_acl(Bucket=bucket_name, Key=object_key)
            for grant in acl.get('Grants', []):
                grantee = grant.get('Grantee', {})
                if grantee.get('URI') == 'http://acs.amazonaws.com/groups/global/AllUsers':
                    print(f"CRITICAL: Public access leak detected on {object_key}! Stripping ACL permissions...")
                    
                    # Lock down target back to private configurations
                    s3.put_object_acl(Bucket=bucket_name, Key=object_key, ACL='private')
                    
                    # Record tracking item row to Audit Ledger
                    table.put_item(
                        Item={
                            'RemediationId': str(uuid.uuid4()),
                            'Timestamp': str(datetime.utcnow()),
                            'ResourceTarget': f"{bucket_name}/{object_key}",
                            'ResourceType': 'S3Object',
                            'Violation': 'Public Read ACL detected! Data exposure risk.',
                            'Status': 'Remediated: Overwritten to Private',
                            'EngineVersion': 'V3-Final-Prod'
                        }
                    )
        except Exception as e:
            print(f"Execution Failure tracking item: {str(e)}")
            raise e
            
    return {"statusCode": 200, "body": "Processing complete"}
