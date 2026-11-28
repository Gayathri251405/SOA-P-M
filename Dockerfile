ARG SERVICE
FROM maven:3.9.16-eclipse-temurin-25 AS build
ARG SERVICE
WORKDIR /workspace
COPY . .
RUN mvn -B -pl ${SERVICE} -am package -DskipTests

FROM eclipse-temurin:25-jre
ARG SERVICE
WORKDIR /app
COPY --from=build /workspace/${SERVICE}/target/${SERVICE}-1.0.0.jar app.jar
EXPOSE 8080
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75.0", "-jar", "/app/app.jar"]
