import ShadowCore
import ShadowText

let chapterSummarizeSchema: OrderedJSON = pipelineShape(
  [
    ("summary", pipelineText(minLength: 1, description: "2-3 sentence summary of what happened in the chapter, past tense")),
    ("state", chapterContinuationStateSchema),
  ], required: ["summary", "state"])

let chapterSummarizeSchemaName = "chapter-summarize"
