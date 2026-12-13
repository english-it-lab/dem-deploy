import { expect, test } from "@playwright/test";

// Smoke tests of the assembled product: they check that the released images work together,
// not the business logic (that is covered by each service's own CI).

test("the frontend renders the application without script errors", async ({ page }) => {
  const errors: string[] = [];
  page.on("pageerror", (error) => errors.push(error.message));

  const response = await page.goto("/");

  expect(response?.ok()).toBe(true);
  await expect(page.locator("#root")).not.toBeEmpty();
  expect(errors).toEqual([]);
});

test("client-side routes fall back to index.html", async ({ request }) => {
  const response = await request.get("/events");

  expect(response.ok()).toBe(true);
  expect(response.headers()["content-type"]).toContain("text/html");
});

test("the container renders the runtime config", async ({ request }) => {
  const response = await request.get("/config.js");

  expect(response.ok()).toBe(true);
  expect(await response.text()).toContain('VITE_API_BASE_URL: "/api/v1"');
});

test("the API answers through the frontend proxy on a migrated database", async ({ request }) => {
  // GET /events/ is public and reads a table, so it fails if the backend, the proxy,
  // the database or the migrations are broken.
  const response = await request.get("/api/v1/events/");

  expect(response.status()).toBe(200);
  expect(Array.isArray(await response.json())).toBe(true);
});
