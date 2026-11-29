FROM rocker/r-ver:4.6.1
WORKDIR /project
COPY . /project
RUN R CMD INSTALL .
CMD ["Rscript", "scripts/reproduce.R"]

