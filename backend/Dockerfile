FROM eclipse-temurin:21-jdk AS build
WORKDIR /app
COPY pom.xml .
COPY .mvn .mvn
COPY mvnw .
COPY mvnw.cmd .
RUN sed -i 's/\r$//' mvnw && chmod +x mvnw && ./mvnw dependency:go-offline -B
COPY src src
RUN ./mvnw package -DskipTests -B

FROM eclipse-temurin:21-jre
RUN groupadd -r carvigym && useradd -r -g carvigym -m -d /home/carvigym -s /sbin/nologin carvigym \
    && mkdir -p /app /uploads /home/carvigym/.carvigym \
    && chown -R carvigym:carvigym /app /uploads /home/carvigym
WORKDIR /app
# Copy only the Spring Boot boot jar (excludes *.jar.original)
COPY --from=build --chown=carvigym:carvigym /app/target/carvigym-api-*.jar /app/app.jar
RUN test -f /app/app.jar
USER carvigym
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=40s --retries=3 \
    CMD ["sh", "-c", "curl -fsS http://127.0.0.1:8080/api/health || wget -qO- http://127.0.0.1:8080/api/health >/dev/null || exit 1"]
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75.0", "-Djava.security.egd=file:/dev/./urandom", "-jar", "app.jar"]
