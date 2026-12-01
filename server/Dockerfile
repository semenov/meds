# Production image for `homebase deploy`. The binary is cross-compiled on the Mac by
# deploy.sh (pure-Go SQLite, no CGO); the image only copies it in.
FROM gcr.io/distroless/static-debian12
WORKDIR /app
COPY bin/meds-linux-amd64 /app/meds
ENV HOST=0.0.0.0 PORT=8080 DATA_DIR=/data
EXPOSE 8080
ENTRYPOINT ["/app/meds"]
