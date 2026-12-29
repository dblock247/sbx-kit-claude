export interface Settings {
  brokerUrl: string;
  namespace: string;
  agentName: string;
  autoReply: boolean;
  username?: string;
  password?: string;
}

export const validName = (value: unknown): value is string =>
  typeof value === "string" && value.length > 0 && value.length <= 80 &&
  value === value.trim() && !/[\u0000-\u001f\u007f-\u009f]/u.test(value);

export function loadSettings(env = process.env): Settings {
  const brokerUrl = env.CLAUDE_MQTT_BROKER_URL ?? "";
  const url = URL.parse(brokerUrl);
  if (!url || !["mqtts:", "wss:"].includes(url.protocol) || !url.hostname ||
      /[\u0000-\u0020\u007f-\u009f]/u.test(brokerUrl) || url.username || url.password || url.search || url.hash) {
    throw new Error("Set CLAUDE_MQTT_BROKER_URL to a TLS listener (mqtts:// or wss://), without embedded credentials, query, or fragment.");
  }
  const namespace = env.CLAUDE_MQTT_NAMESPACE ?? "claude/agents";
  if (namespace.length > 128 || !/^[a-z0-9_-]+(?:\/[a-z0-9_-]+)*$/i.test(namespace)) {
    throw new Error("Invalid CLAUDE_MQTT_NAMESPACE.");
  }
  const agentName = env.CLAUDE_MQTT_AGENT_NAME ?? "Claude";
  if (!validName(agentName)) throw new Error("Invalid CLAUDE_MQTT_AGENT_NAME.");
  const username = env.CLAUDE_MQTT_USERNAME || undefined;
  const password = env.CLAUDE_MQTT_PASSWORD || undefined;
  if (password !== undefined && !username) throw new Error("MQTT password requires a username.");
  const autoReply = env.CLAUDE_MQTT_AUTO_REPLY ?? "1";
  if (autoReply !== "0" && autoReply !== "1") throw new Error("CLAUDE_MQTT_AUTO_REPLY must be 0 or 1.");
  return { brokerUrl, namespace, agentName, autoReply: autoReply === "1", username, password };
}
