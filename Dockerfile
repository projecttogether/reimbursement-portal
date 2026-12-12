FROM ghcr.io/astral-sh/uv:0.13.14@sha256:c27ad011934a5ce853963fef628d402706dac38f6621bf9ccdae416e8fb225e8 AS uv

FROM python:3.13-slim-trixie@sha256:168d3a5d10f2152f8e8d77b6843ac82c22a846cfefeef7afdf9aa630404e82a7 AS base
COPY --from=uv /uv /usr/local/bin/uv
RUN apt-get update && apt-get install -y --no-install-recommends \
    libpango-1.0-0 libpangoft2-1.0-0 libharfbuzz-subset0 fonts-dejavu-core libseccomp2 \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --gid 10001 portal && useradd --uid 10001 --gid portal --create-home portal
WORKDIR /app
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 UV_COMPILE_BYTECODE=1 UV_LINK_MODE=copy
COPY pyproject.toml uv.lock ./

FROM base AS test
RUN uv sync --locked
COPY . .
RUN mkdir -p var/private && chown -R portal:portal /app
USER portal
ENV PATH="/app/.venv/bin:$PATH"
CMD ["pytest", "-q"]

FROM base AS assets
# The stylesheet is built here with the pinned standalone Tailwind CLI.
COPY scripts/tailwind.py scripts/
COPY portal portal
RUN python scripts/tailwind.py build

FROM base AS runtime
RUN uv sync --locked --no-dev
COPY . .
COPY --from=assets /app/portal/static/portal/ui.css portal/static/portal/ui.css
# Static assets need only development defaults.
RUN env -i PATH="$PATH" PYTHONDONTWRITEBYTECODE=1 DJANGO_DEBUG=1 DEPLOYMENT_ENV=development \
    /app/.venv/bin/python manage.py collectstatic --noinput \
    && mkdir -p var/private && chown -R portal:portal /app
# The Deploy workflow sets the version (the commit); images built from source have none.
ARG APP_VERSION=""
ENV APP_VERSION=${APP_VERSION}
USER portal
ENV PATH="/app/.venv/bin:$PATH"
EXPOSE 8000
CMD ["sh", "/app/scripts/start-web.sh"]
