export interface ThreadDataApp {
  webpageurl: string
  totalCount: number
  pageNo: number
  pageSize: number
  list: PostListApp[]
}

export interface PostListApp {
  pid: number
  fid: number
  tid: number
  author: string
  authorid: number
  dateline: number
  message: string
  status: number
  position?: number // 仅在同 PID 缺少 mobile 楼层标号时使用
  blocked: boolean
  e: number
  customstatus: string
  grouptitle: string
  gorupid: number
  avatarurl: string
}
