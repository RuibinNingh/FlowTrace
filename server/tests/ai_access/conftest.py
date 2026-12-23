import pytest
from ai_helpers import application
from fastapi.testclient import TestClient


@pytest.fixture(scope="module")
def client(postgres_engine):
    # One application for the module: its lifespan disposes the engine on exit,
    # which only closes pooled connections.
    with TestClient(application(postgres_engine)) as value:
        yield value


@pytest.fixture(autouse=True)
def fresh_limits(client):
    endpoint_app = next(
        route.app for route in client.app.routes if getattr(route, "path", "") == "/mcp"
    )
    endpoint_app.requests.events.clear()
    endpoint_app.failures.events.clear()
    return endpoint_app
