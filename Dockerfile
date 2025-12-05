FROM postgres:15 
ENV POSTGRES_USER=usuario
ENV POSTGRES_PASSWORD=contraseña
ENV POSTGRES_DB=countries
COPY ./*.sql /docker-entrypoint-initdb.d/ 
EXPOSE 5432