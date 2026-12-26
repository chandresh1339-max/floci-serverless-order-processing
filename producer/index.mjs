import { randomUUID } from "node:crypto";
import { SQSClient, SendMessageCommand } from "@aws-sdk/client-sqs";

const endpoint = process.env.AWS_ENDPOINT_URL;
const sqs = new SQSClient({ region: process.env.AWS_REGION || "us-east-1", ...(endpoint ? { endpoint } : {}) });
const response = (statusCode, body) => ({ statusCode, headers: { "content-type": "application/json" }, body: JSON.stringify(body) });

export const handler = async (event) => {
  let input;
  try { input = typeof event?.body === "string" ? JSON.parse(event.body) : (event?.body ?? event); }
  catch { return response(400, { message: "Request body must be valid JSON" }); }
  if (!input || typeof input !== "object") return response(400, { message: "A JSON object is required" });
  if (typeof input.customerId !== "string" || !input.customerId.trim()) return response(400, { message: "customerId is required" });
  if (!Array.isArray(input.items) || input.items.length === 0) return response(400, { message: "items must be a non-empty array" });

  const order = { orderId: input.orderId || randomUUID(), customerId: input.customerId.trim(), items: input.items, status: "RECEIVED", createdAt: new Date().toISOString(), ...(input.simulateFailure === true ? { simulateFailure: true } : {}) };
  try {
    await sqs.send(new SendMessageCommand({ QueueUrl: process.env.ORDERS_QUEUE_URL, MessageBody: JSON.stringify(order) }));
    return response(202, { orderId: order.orderId, status: "QUEUED" });
  } catch (error) {
    console.error("Failed to enqueue order", { name: error.name, message: error.message, orderId: order.orderId });
    return response(500, { message: "Unable to queue order" });
  }
};
