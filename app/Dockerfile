# syntax=docker/dockerfile:1.7
#
# UBsend web application image.
# ASSUMPTION (see README): the IIS/Windows app is, or will be, an ASP.NET Core
# application. If it is classic .NET Framework it needs a Windows container and a
# Windows node pool instead - that is one of the questions to ask UBsend first.
#
# Design goals: small, no shell, non-root, reproducible, built ONCE and promoted by digest.

ARG DOTNET_VERSION=10.0

# ---- build stage: SDK, never shipped -------------------------------------------------
FROM mcr.microsoft.com/dotnet/sdk:${DOTNET_VERSION} AS build
WORKDIR /src

# Restore first so the dependency layer is cached until a .csproj changes.
COPY src/UBsend.Web/UBsend.Web.csproj src/UBsend.Web/
RUN dotnet restore src/UBsend.Web/UBsend.Web.csproj

COPY src/ src/
RUN dotnet publish src/UBsend.Web/UBsend.Web.csproj \
      --configuration Release \
      --no-restore \
      --output /app/publish \
      -p:UseAppHost=false

# ---- runtime stage: "chiseled" Ubuntu = no shell, no package manager, non-root ------
FROM mcr.microsoft.com/dotnet/aspnet:${DOTNET_VERSION}-noble-chiseled AS runtime
WORKDIR /app

COPY --from=build /app/publish .

# Unprivileged port (no NET_BIND_SERVICE needed); TLS is terminated at the WAF.
ENV ASPNETCORE_HTTP_PORTS=8080 \
    DOTNET_EnableDiagnostics=0
EXPOSE 8080

# Chiseled images ship a non-root user (UID 1654). Kubernetes also enforces runAsNonRoot.
# APP_UID is a numeric id defined by the base image.
# hadolint ignore=DL3066
USER $APP_UID

# No HEALTHCHECK: there is no shell/curl in the image. Kubernetes probes
# (/healthz/live, /healthz/ready) are the health contract; see k8s/base/deployment.yaml.
ENTRYPOINT ["dotnet", "UBsend.Web.dll"]
