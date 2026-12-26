import { DynamoDBClient, PutItemCommand } from "@aws-sdk/client-dynamodb";

const endpoint = process.env.AWS_ENDPOINT_URL;
const dynamodb = new DynamoDBClient({ region: process.env.AWS_REGION || "us-east-1", ...(endpoint ? { endpoint } : {}) });

export const handler = async (event) => {
  for (const record of event?.Records ?? []) {
    let order;
    try {
      order = JSON.parse(record.body);
      if (!order.orderId || !order.customerId) throw new Error("Message must contain orderId and customerId");
      if (order.simulateFailure === true) throw new Error("Intentional lab failure (simulateFailure=true)");
      await dynamodb.send(new PutItemCommand({
        TableName: process.env.ORDERS_TABLE,
        Item: { orderId: { S: String(order.orderId) }, customerId: { S: String(order.customerId) }, status: { S: "PROCESSED" }, items: { S: JSON.stringify(order.items ?? []) }, createdAt: { S: String(order.createdAt ?? new Date().toISOString()) } },
        ConditionExpression: "attribute_not_exists(orderId)"
      }));
      console.info("Order persisted", { orderId: order.orderId });
    } catch (error) {
      if (error.name === "ConditionalCheckFailedException") { console.info("Duplicate delivery ignored", { orderId: order?.orderId }); continue; }
      console.error("Order processing failed", { orderId: order?.orderId, messageId: record.messageId, name: error.name, message: error.message });
      throw error;
    }
  }
  return { batchItemFailures: [] };
};
