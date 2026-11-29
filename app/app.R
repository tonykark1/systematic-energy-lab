if (!requireNamespace("shiny", quietly = TRUE)) {
  stop("Install the optional 'shiny' package to run this local dashboard")
}

root <- normalizePath(file.path(getwd(), ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "DESCRIPTION"))) root <- normalizePath(getwd())

ui <- shiny::fluidPage(
  shiny::titlePanel("Systematic Energy Lab"),
  shiny::sidebarLayout(
    shiny::sidebarPanel(
      shiny::selectInput("series", "Series", c("net_return", "gross_return", "benchmark_return")),
      shiny::helpText("Synthetic data: research workflow demonstration only.")
    ),
    shiny::mainPanel(shiny::plotOutput("wealth"), shiny::tableOutput("metrics"))
  )
)

server <- function(input, output, session) {
  returns <- read.csv(file.path(root, "outputs", "multi_asset_returns.csv"))
  metrics <- read.csv(file.path(root, "outputs", "strategy_metrics.csv"))
  output$wealth <- shiny::renderPlot({
    x <- returns[[input$series]]
    plot(as.Date(returns$date), cumprod(1 + x), type = "l", xlab = "Date", ylab = "Growth of 1")
  })
  output$metrics <- shiny::renderTable(metrics)
}

shiny::shinyApp(ui, server)

